/// Static reference metadata (ISO 639-1 languages, safety report categories,
/// and baseline platform guidelines text fallback when unconfigured).
///
/// NOTE: Never put fake users, fake communities, or fake chat messages here.
class LanguageOption {
  const LanguageOption(this.code, this.label, this.nativeLabel);

  final String code;
  final String label;
  final String nativeLabel;
}

abstract final class CuratedCatalog {
  static const List<LanguageOption> languages = [
    LanguageOption('en', 'English', 'English'),
    LanguageOption('hi', 'Hindi', 'हिन्दी'),
    LanguageOption('mr', 'Marathi', 'मराठी'),
    LanguageOption('ta', 'Tamil', 'தமிழ்'),
    LanguageOption('te', 'Telugu', 'తెలుగు'),
    LanguageOption('bn', 'Bengali', 'বাংলা'),
    LanguageOption('es', 'Spanish', 'Español'),
    LanguageOption('fr', 'French', 'Français'),
    LanguageOption('de', 'German', 'Deutsch'),
    LanguageOption('ja', 'Japanese', '日本語'),
    LanguageOption('pt', 'Portuguese', 'Português'),
    LanguageOption('ar', 'Arabic', 'العربية'),
  ];

  static String languageLabel(String code) {
    for (final lang in languages) {
      if (lang.code == code) return lang.label;
    }
    return code.toUpperCase();
  }

  static const List<MapEntry<String, String>> reportReasons = [
    MapEntry('harassment', 'Harassment or bullying'),
    MapEntry('hate_speech', 'Hate speech or discrimination'),
    MapEntry('spam', 'Spam or unwanted solicitation'),
    MapEntry('unsafe_content', 'Unsafe or explicit content'),
    MapEntry('impersonation', 'Impersonation'),
    MapEntry('privacy_violation', 'Sharing private information'),
    MapEntry('other', 'Other safety concern'),
  ];

  static const String currentGuidelinesFallbackVersion = '1.0.0';

  static const String platformGuidelinesFallback = '''
## Welcome to Hearth

Hearth is built for calm, thoughtful, interest-based conversations. Every member agrees to uphold these baseline safety standards across communities, text channels, and live video rooms.

### 1. Consent & Respect
Treat every member with dignity. Do not pressure anyone to turn on their camera, unmute their microphone, or accept a direct connection.

### 2. No Harassment or Hate
Harassment, threats, slurs, discrimination, and targeted pile-ons are strictly prohibited and result in immediate moderation review.

### 3. Protect Privacy
Never record rooms, screenshot others without consent, or share personal information (addresses, phone numbers, private messages) without permission.

### 4. Stay On-Topic & Moderated
Each community publishes its own house rules. Respect hosts and moderators when they redirect a conversation, mute disruptive audio, or close a room.

### 5. Report Concerns Early
Use the Report or Block menu on any user, community, room, or message. Blocking immediately suppresses visibility, invites, and messages in both directions.
''';
}
