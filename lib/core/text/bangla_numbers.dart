/// Turns digits inside Bangla text into spoken Bangla words, e.g.
/// "২০২৬ সালে ৩.৫ ঘণ্টা" → "দুই হাজার ছাব্বিশ সালে তিন দশমিক পাঁচ ঘণ্টা".
/// The offline Bangladeshi voices read letters only (they have no token for
/// some digits), so numbers must be written out before synthesis.
class BanglaNumbers {
  static const _ones = [
    'শূন্য', 'এক', 'দুই', 'তিন', 'চার', 'পাঁচ', 'ছয়', 'সাত', 'আট', 'নয়', //
    'দশ', 'এগারো', 'বারো', 'তেরো', 'চৌদ্দ', 'পনেরো', 'ষোলো', 'সতেরো', 'আঠারো', 'উনিশ',
    'বিশ', 'একুশ', 'বাইশ', 'তেইশ', 'চব্বিশ', 'পঁচিশ', 'ছাব্বিশ', 'সাতাশ', 'আটাশ', 'ঊনত্রিশ',
    'ত্রিশ', 'একত্রিশ', 'বত্রিশ', 'তেত্রিশ', 'চৌত্রিশ', 'পঁয়ত্রিশ', 'ছত্রিশ', 'সাঁইত্রিশ', 'আটত্রিশ', 'ঊনচল্লিশ',
    'চল্লিশ', 'একচল্লিশ', 'বিয়াল্লিশ', 'তেতাল্লিশ', 'চুয়াল্লিশ', 'পঁয়তাল্লিশ', 'ছেচল্লিশ', 'সাতচল্লিশ', 'আটচল্লিশ', 'ঊনপঞ্চাশ',
    'পঞ্চাশ', 'একান্ন', 'বায়ান্ন', 'তিপ্পান্ন', 'চুয়ান্ন', 'পঞ্চান্ন', 'ছাপ্পান্ন', 'সাতান্ন', 'আটান্ন', 'ঊনষাট',
    'ষাট', 'একষট্টি', 'বাষট্টি', 'তেষট্টি', 'চৌষট্টি', 'পঁয়ষট্টি', 'ছেষট্টি', 'সাতষট্টি', 'আটষট্টি', 'ঊনসত্তর',
    'সত্তর', 'একাত্তর', 'বাহাত্তর', 'তিয়াত্তর', 'চুয়াত্তর', 'পঁচাত্তর', 'ছিয়াত্তর', 'সাতাত্তর', 'আটাত্তর', 'ঊনআশি',
    'আশি', 'একাশি', 'বিরাশি', 'তিরাশি', 'চুরাশি', 'পঁচাশি', 'ছিয়াশি', 'সাতাশি', 'আটাশি', 'ঊননব্বই',
    'নব্বই', 'একানব্বই', 'বিরানব্বই', 'তিরানব্বই', 'চুরানব্বই', 'পঁচানব্বই', 'ছিয়ানব্বই', 'সাতানব্বই', 'আটানব্বই', 'নিরানব্বই',
  ];

  static int _digit(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x09E6 && c <= 0x09EF) return c - 0x09E6;
    return -1;
  }

  /// Spoken form of a non-negative integer (Indian/Bangladeshi grouping).
  static String words(int n) {
    if (n < 100) return _ones[n];
    final parts = <String>[];
    var rest = n;
    final crore = rest ~/ 10000000;
    rest %= 10000000;
    if (crore > 0) parts.add('${words(crore)} কোটি');
    final lakh = rest ~/ 100000;
    rest %= 100000;
    if (lakh > 0) parts.add('${_ones[lakh]} লাখ');
    final thousand = rest ~/ 1000;
    rest %= 1000;
    if (thousand > 0) parts.add('${_ones[thousand]} হাজার');
    final hundred = rest ~/ 100;
    rest %= 100;
    if (hundred > 0) parts.add('${_ones[hundred]}শো');
    if (rest > 0) parts.add(_ones[rest]);
    return parts.join(' ');
  }

  static String _digitsOneByOne(String s) {
    final out = <String>[];
    for (final c in s.codeUnits) {
      final d = _digit(c);
      if (d >= 0) out.add(_ones[d]);
    }
    return out.join(' ');
  }

  /// Replaces every number in [text] with Bangla words.
  static String expand(String text) {
    final sb = StringBuffer();
    var i = 0;
    while (i < text.length) {
      if (_digit(text.codeUnitAt(i)) < 0) {
        sb.writeCharCode(text.codeUnitAt(i));
        i++;
        continue;
      }
      var j = i;
      final digits = StringBuffer();
      while (j < text.length) {
        final c = text.codeUnitAt(j);
        final d = _digit(c);
        if (d >= 0) {
          digits.write(d);
          j++;
        } else if (c == 0x2C && j + 1 < text.length && _digit(text.codeUnitAt(j + 1)) >= 0) {
          j++; // thousands separator "1,000"
        } else {
          break;
        }
      }
      var spoken = '';
      final whole = digits.toString();
      // Long digit strings (phone numbers, IDs) are read digit by digit;
      // a leading zero ("017…") too.
      if (whole.length > 9 || (whole.length > 1 && whole.startsWith('0'))) {
        spoken = _digitsOneByOne(whole);
      } else {
        spoken = words(int.parse(whole));
      }
      // Decimal part: "3.5" → "তিন দশমিক পাঁচ"
      if (j + 1 < text.length && text.codeUnitAt(j) == 0x2E && _digit(text.codeUnitAt(j + 1)) >= 0) {
        var k = j + 1;
        final frac = StringBuffer();
        while (k < text.length && _digit(text.codeUnitAt(k)) >= 0) {
          frac.writeCharCode(text.codeUnitAt(k));
          k++;
        }
        spoken = '$spoken দশমিক ${_digitsOneByOne(frac.toString())}';
        j = k;
      }
      sb.write(spoken);
      i = j;
    }
    return sb.toString();
  }
}
