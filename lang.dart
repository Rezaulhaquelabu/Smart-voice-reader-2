/// The three reading languages supported by Smart Voice Reader.
enum Lang {
  bn('bn', 'বাংলা', 'bn-BD'),
  en('en', 'English', 'en-US'),
  ar('ar', 'العربية', 'ar-SA');

  const Lang(this.code, this.nativeName, this.defaultLocale);

  /// ISO 639-1 code.
  final String code;

  /// Name written in the language itself.
  final String nativeName;

  /// BCP-47 locale used when no explicit voice is chosen.
  final String defaultLocale;

  bool get isRtl => this == Lang.ar;

  static Lang fromCode(String code) =>
      Lang.values.firstWhere((l) => l.code == code, orElse: () => Lang.en);

  /// True when [locale] (e.g. `bn_IN`, `ar-EG`, `en`) belongs to this language.
  bool matchesLocale(String locale) {
    final l = locale.toLowerCase().replaceAll('_', '-');
    return l == code || l.startsWith('$code-');
  }
}
