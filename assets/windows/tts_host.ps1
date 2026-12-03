# Smart Voice Reader - Windows speech host
# Runs inside Windows PowerShell 5.1 (powershell.exe) and talks JSON lines
# over stdin/stdout with the Flutter app.
#
# Engines:
#   onecore : Windows.Media.SpeechSynthesis (WinRT) - the modern voices shown in
#             Settings > Time & language > Speech (e.g. Microsoft Hoda / Naayf for
#             Arabic, David / Zira / Mark for English). Gives word timings.
#   sapi    : System.Speech (SAPI 5 "Desktop" voices and 3rd-party SAPI voices).
#
# Requests (one JSON object per line):
#   {"id":1,"cmd":"voices"}
#   {"id":2,"cmd":"synth","engine":"onecore","voice":"<id>","text_b64":"...","rate":1.0,"out":"C:\\x.wav"}
#   {"id":3,"cmd":"ocr_langs"}
#   {"id":4,"cmd":"quit"}

$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

Add-Type -AssemblyName System.Runtime.WindowsRuntime
Add-Type -AssemblyName System.Speech

$script:asTaskOp = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]

function Await($op, [Type]$resultType) {
    $m = $script:asTaskOp.MakeGenericMethod($resultType)
    $task = $m.Invoke($null, @($op))
    $task.Wait(-1) | Out-Null
    return $task.Result
}

$script:hasOneCore = $true
try {
    [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime] | Out-Null
    $script:oneCore = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
} catch {
    $script:hasOneCore = $false
}
$script:sapi = New-Object System.Speech.Synthesis.SpeechSynthesizer

function Send($obj) {
    $json = $obj | ConvertTo-Json -Compress -Depth 6
    [Console]::Out.WriteLine($json)
    [Console]::Out.Flush()
}

function Get-Voices {
    $list = New-Object System.Collections.ArrayList
    if ($script:hasOneCore) {
        foreach ($v in [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices) {
            [void]$list.Add(@{
                engine = 'onecore'; id = $v.Id; name = $v.DisplayName;
                locale = $v.Language; gender = $v.Gender.ToString()
            })
        }
    }
    foreach ($iv in $script:sapi.GetInstalledVoices()) {
        if (-not $iv.Enabled) { continue }
        $vi = $iv.VoiceInfo
        [void]$list.Add(@{
            engine = 'sapi'; id = $vi.Name; name = $vi.Name;
            locale = $vi.Culture.Name; gender = $vi.Gender.ToString()
        })
    }
    return ,$list
}

function Synth-OneCore($req, [string]$text) {
    $synth = $script:oneCore
    $voice = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices | Where-Object { $_.Id -eq $req.voice } | Select-Object -First 1
    if ($null -eq $voice) { throw "Voice not found: $($req.voice)" }
    $synth.Voice = $voice
    $rate = [double]$req.rate
    if ($rate -lt 0.5) { $rate = 0.5 }
    if ($rate -gt 6.0) { $rate = 6.0 }
    $synth.Options.SpeakingRate = $rate
    try { $synth.Options.IncludeWordBoundaryMetadata = $true } catch { }

    $stream = Await ($synth.SynthesizeTextToStreamAsync($text)) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
    $marks = New-Object System.Collections.ArrayList
    try {
        foreach ($track in $stream.TimedMetadataTracks) {
            foreach ($cue in $track.Cues) {
                $s = $cue.StartPositionInInput
                $e = $cue.EndPositionInInput
                if ($null -ne $s -and $null -ne $e) {
                    [void]$marks.Add(@([int]$s, ([int]$e + 1), [int]$cue.StartTime.TotalMilliseconds))
                }
            }
        }
    } catch { }

    $netStream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($stream.GetInputStreamAt(0))
    $fs = [System.IO.File]::Create($req.out)
    try { $netStream.CopyTo($fs) } finally { $fs.Dispose(); $netStream.Dispose(); $stream.Dispose() }
    return ,$marks
}

function Synth-Sapi($req, [string]$text) {
    $s = $script:sapi
    $s.SelectVoice($req.voice)
    # SAPI rate is -10..10; map 0.5x..2x to roughly -5..+5
    $r = [Math]::Round(([Math]::Log([double]$req.rate) / [Math]::Log(2)) * 5)
    if ($r -lt -10) { $r = -10 }
    if ($r -gt 10) { $r = 10 }
    $s.Rate = [int]$r
    $fmt = New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(24000, [System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen, [System.Speech.AudioFormat.AudioChannel]::Mono)
    $s.SetOutputToWaveFile($req.out, $fmt)
    try { $s.Speak($text) } finally { $s.SetOutputToNull() }
    return ,(New-Object System.Collections.ArrayList)
}

$script:asTaskActionProgress = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1'
})[0]

# WAV -> MP3 with the Windows Media Foundation MP3 encoder (built into Windows 10/11).
function Convert-ToMp3($req) {
    [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime] | Out-Null
    [Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType = WindowsRuntime] | Out-Null

    $src = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($req.in)) ([Windows.Storage.StorageFile])
    $outDir = [System.IO.Path]::GetDirectoryName($req.out)
    $outName = [System.IO.Path]::GetFileName($req.out)
    $folder = Await ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($outDir)) ([Windows.Storage.StorageFolder])
    $dst = Await ($folder.CreateFileAsync($outName, [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])

    $quality = [Windows.Media.MediaProperties.AudioEncodingQuality]::Medium
    if ($req.quality -eq 'high') { $quality = [Windows.Media.MediaProperties.AudioEncodingQuality]::High }
    $encProfile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp3($quality)
    $transcoder = New-Object Windows.Media.Transcoding.MediaTranscoder
    $prep = Await ($transcoder.PrepareFileTranscodeAsync($src, $dst, $encProfile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
    if (-not $prep.CanTranscode) { throw "MP3 encoder unavailable: $($prep.FailureReason)" }
    $m = $script:asTaskActionProgress.MakeGenericMethod([double])
    $task = $m.Invoke($null, @($prep.TranscodeAsync()))
    $task.Wait(-1) | Out-Null
}

function Get-OcrLangs {
    try {
        [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null
        return ,@([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages | ForEach-Object { $_.LanguageTag })
    } catch { return ,@() }
}

Send @{ id = 0; ok = $true; ready = $true; onecore = $script:hasOneCore }

$script:running = $true
while ($script:running) {
    $line = [Console]::In.ReadLine()
    if ($null -eq $line) { break }
    if ($line.Trim().Length -eq 0) { continue }
    $req = $null
    try {
        $req = $line | ConvertFrom-Json
        switch ($req.cmd) {
            'voices' { Send @{ id = $req.id; ok = $true; voices = (Get-Voices) } }
            'synth' {
                $text = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($req.text_b64))
                if ($req.engine -eq 'sapi') { $marks = Synth-Sapi $req $text }
                else { $marks = Synth-OneCore $req $text }
                Send @{ id = $req.id; ok = $true; marks = $marks }
            }
            'to_mp3' { Convert-ToMp3 $req; Send @{ id = $req.id; ok = $true } }
            'ocr_langs' { Send @{ id = $req.id; ok = $true; langs = (Get-OcrLangs) } }
            'quit' { Send @{ id = $req.id; ok = $true }; $script:running = $false }
            default { Send @{ id = $req.id; ok = $false; error = "Unknown command $($req.cmd)" } }
        }
    } catch {
        $rid = 0
        if ($null -ne $req -and $null -ne $req.id) { $rid = $req.id }
        Send @{ id = $rid; ok = $false; error = $_.Exception.Message }
    }
}
