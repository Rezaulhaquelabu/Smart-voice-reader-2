package com.smartvoice.reader

import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.view.WindowManager
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

/**
 * Hosts two platform channels used by the Flutter UI:
 *  - smart_voice_reader/tts : Android TextToSpeech (voices, synthesizeToFile with word ranges)
 *  - smart_voice_reader/ocr : Tesseract OCR for Bangla / Arabic / English
 */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ttsEngine: String? = null
    private var ttsReady = false
    private var ttsInitializing = false
    private val pendingInit = mutableListOf<(Boolean) -> Unit>()

    /** Pending synthesizeToFile requests keyed by utterance id. */
    private class Job(val result: MethodChannel.Result) {
        val ranges = mutableListOf<List<Int>>()
    }
    private val jobs = ConcurrentHashMap<String, Job>()
    private var nextId = 0

    private val ocrExecutor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "smart_voice_reader/tts").setMethodCallHandler { call, result ->
            try {
                handleTts(call, result)
            } catch (e: Exception) {
                result.error("tts_error", e.message ?: e.toString(), null)
            }
        }
        MethodChannel(messenger, "smart_voice_reader/screen").setMethodCallHandler { call, result ->
            if (call.method == "keepOn") {
                val on = call.argument<Boolean>("on") ?: false
                runOnUiThread {
                    if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "smart_voice_reader/ocr").setMethodCallHandler { call, result ->
            when (call.method) {
                "recognize" -> recognize(call, result)
                else -> result.notImplemented()
            }
        }
    }

    // ---------------------------------------------------------------- TTS

    private fun ensureTts(engine: String?, force: Boolean, done: (Boolean) -> Unit) {
        if (force || engine != ttsEngine) {
            tts?.shutdown()
            tts = null
            ttsReady = false
            ttsInitializing = false
            ttsEngine = engine
        }
        if (ttsReady && tts != null) { done(true); return }
        pendingInit.add(done)
        if (ttsInitializing) return
        ttsInitializing = true
        val listener = TextToSpeech.OnInitListener { status ->
            main.post {
                ttsInitializing = false
                ttsReady = status == TextToSpeech.SUCCESS
                if (ttsReady) tts?.setOnUtteranceProgressListener(progressListener)
                val callbacks = pendingInit.toList()
                pendingInit.clear()
                callbacks.forEach { it(ttsReady) }
            }
        }
        tts = if (engine.isNullOrEmpty()) TextToSpeech(applicationContext, listener)
        else TextToSpeech(applicationContext, listener, engine)
    }

    private val progressListener = object : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {}

        override fun onDone(utteranceId: String?) {
            val job = utteranceId?.let { jobs.remove(it) } ?: return
            main.post {
                job.result.success(mapOf("ranges" to job.ranges.toList()))
            }
        }

        @Deprecated("Deprecated in Java")
        override fun onError(utteranceId: String?) {
            fail(utteranceId, -1)
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            fail(utteranceId, errorCode)
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            fail(utteranceId, -100)
        }

        override fun onRangeStart(utteranceId: String?, start: Int, end: Int, frame: Int) {
            val job = utteranceId?.let { jobs[it] } ?: return
            synchronized(job) { job.ranges.add(listOf(start, end, frame)) }
        }
    }

    private fun fail(utteranceId: String?, code: Int) {
        val job = utteranceId?.let { jobs.remove(it) } ?: return
        val msg = when (code) {
            TextToSpeech.ERROR_NETWORK, TextToSpeech.ERROR_NETWORK_TIMEOUT ->
                "Voice needs internet (network error)"
            TextToSpeech.ERROR_NOT_INSTALLED_YET -> "Voice data is not downloaded yet"
            TextToSpeech.ERROR_OUTPUT -> "Could not write audio file"
            TextToSpeech.ERROR_SYNTHESIS -> "Engine failed to synthesize this text"
            TextToSpeech.ERROR_SERVICE -> "TTS service error"
            TextToSpeech.ERROR_INVALID_REQUEST -> "Invalid TTS request"
            -100 -> "Stopped"
            else -> "TTS error ($code)"
        }
        main.post { job.result.error("synth_failed", msg, code) }
    }

    private fun handleTts(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "init" -> {
                val engine = call.argument<String>("engine")
                val force = call.argument<Boolean>("force") ?: false
                ensureTts(engine, force) { ok -> result.success(ok) }
            }
            "getEngines" -> {
                val probe = tts ?: TextToSpeech(applicationContext) { }
                result.success(probe.engines.map { mapOf("name" to it.name, "label" to it.label) })
                if (tts == null) probe.shutdown()
            }
            "getDefaultEngine" -> ensureTts(ttsEngine, false) { ok ->
                result.success(if (ok) tts?.defaultEngine else null)
            }
            "getVoices" -> ensureTts(ttsEngine, false) { ok ->
                if (!ok) { result.success(emptyList<Any>()); return@ensureTts }
                val voices: Set<Voice> = try { tts?.voices ?: emptySet() } catch (e: Exception) { emptySet() }
                result.success(voices.map { v ->
                    mapOf(
                        "name" to v.name,
                        "locale" to v.locale.toLanguageTag(),
                        "quality" to v.quality,
                        "latency" to v.latency,
                        "network" to v.isNetworkConnectionRequired,
                        "notInstalled" to v.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED),
                    )
                })
            }
            "isLanguageAvailable" -> ensureTts(ttsEngine, false) { ok ->
                val loc = Locale.forLanguageTag(call.argument<String>("locale") ?: "en")
                result.success(if (ok) tts?.isLanguageAvailable(loc) ?: -2 else -2)
            }
            "synthesize" -> ensureTts(ttsEngine, false) { ok ->
                if (!ok) { result.error("not_ready", "TTS engine failed to start", null); return@ensureTts }
                synthesize(call, result)
            }
            "stop" -> {
                tts?.stop()
                result.success(null)
            }
            "installVoiceData" -> {
                startSafe(Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA).apply {
                    tts?.defaultEngine?.let { setPackage(it) }
                })
                result.success(null)
            }
            "openTtsSettings" -> {
                startSafe(Intent("com.android.settings.TTS_SETTINGS"))
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startSafe(intent: Intent) {
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
        } catch (e: ActivityNotFoundException) {
            startActivity(Intent(android.provider.Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    private fun synthesize(call: MethodCall, result: MethodChannel.Result) {
        val engine = tts ?: run { result.error("not_ready", "TTS not ready", null); return }
        val text = call.argument<String>("text") ?: ""
        val voiceName = call.argument<String>("voice")
        val localeTag = call.argument<String>("locale") ?: "en-US"
        val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
        val path = call.argument<String>("path") ?: run {
            result.error("bad_args", "path missing", null); return
        }

        var voiceSet = false
        if (!voiceName.isNullOrEmpty()) {
            val v = try { engine.voices?.firstOrNull { it.name == voiceName } } catch (e: Exception) { null }
            if (v != null) voiceSet = engine.setVoice(v) == TextToSpeech.SUCCESS
        }
        if (!voiceSet) {
            val r = engine.setLanguage(Locale.forLanguageTag(localeTag))
            if (r == TextToSpeech.LANG_MISSING_DATA || r == TextToSpeech.LANG_NOT_SUPPORTED) {
                result.error("lang_unavailable",
                    "No voice installed for $localeTag. Install it in Android TTS settings.", r)
                return
            }
        }
        engine.setSpeechRate(rate)
        engine.setPitch(1.0f)

        val id = "svr_${nextId++}"
        jobs[id] = Job(result)
        val file = File(path)
        file.parentFile?.mkdirs()
        val params = Bundle()
        val code = engine.synthesizeToFile(text, params, file, id)
        if (code != TextToSpeech.SUCCESS) {
            jobs.remove(id)
            result.error("synth_failed", "synthesizeToFile rejected the request", code)
        }
    }

    // ---------------------------------------------------------------- OCR

    private fun recognize(call: MethodCall, result: MethodChannel.Result) {
        val dataPath = call.argument<String>("dataPath")
        val lang = call.argument<String>("lang") ?: "eng"
        val imagePath = call.argument<String>("imagePath")
        if (dataPath == null || imagePath == null) {
            result.error("bad_args", "dataPath and imagePath are required", null); return
        }
        ocrExecutor.execute {
            val api = TessBaseAPI()
            try {
                if (!api.init(dataPath, lang, TessBaseAPI.OEM_LSTM_ONLY)) {
                    main.post { result.error("ocr_init", "Tesseract init failed for '$lang' (traineddata missing?)", null) }
                    return@execute
                }
                api.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
                api.setVariable("preserve_interword_spaces", "1")
                val bmp = BitmapFactory.decodeFile(imagePath)
                if (bmp == null) {
                    main.post { result.error("ocr_image", "Could not decode image", null) }
                    return@execute
                }
                api.setImage(bmp)
                val text = api.getUTF8Text() ?: ""
                bmp.recycle()
                main.post { result.success(text) }
            } catch (e: Throwable) {
                main.post { result.error("ocr_failed", e.message ?: e.toString(), null) }
            } finally {
                api.recycle()
            }
        }
    }

    override fun onDestroy() {
        tts?.shutdown()
        tts = null
        ocrExecutor.shutdown()
        super.onDestroy()
    }
}
