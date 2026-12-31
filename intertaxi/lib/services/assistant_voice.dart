import 'package:flutter_tts/flutter_tts.dart';

import '../l10n/app_localizations.dart';
import '../utils/trip_briefing.dart';

/// Reads the assistant's sentences aloud.
abstract class AssistantVoice {
  /// Completes when the sentence has been said. False when this phone has no
  /// voice that can say it.
  Future<bool> speak(String sentence);

  Future<void> stop();
}

/// The phone's own speech engine: a Tajik voice where there is one, otherwise
/// a Russian voice reading respelled Tajik.
class SystemAssistantVoice implements AssistantVoice {
  final FlutterTts _tts = FlutterTts();
  String? _language;
  bool _ready = false;

  Future<String?> _prepare() async {
    if (_ready) return _language;
    final wanted = switch (AppLocalizations.language.value) {
      'ru' => const ['ru-RU'],
      'en' => const ['en-US'],
      _ => const ['tg-TJ', 'ru-RU'],
    };
    for (final language in wanted) {
      if (await _tts.isLanguageAvailable(language) == true) {
        await _tts.setLanguage(language);
        _language = language;
        break;
      }
    }
    await _tts.setSpeechRate(0.45);
    await _tts.setPitch(1.05);
    await _tts.awaitSpeakCompletion(true);
    _ready = true;
    return _language;
  }

  @override
  Future<bool> speak(String sentence) async {
    try {
      final language = await _prepare();
      if (language == null) return false;
      var text = sentence;
      if (AppLocalizations.language.value == 'tg') {
        text = spellNumbers(text);
        if (language == 'ru-RU') text = forRussianVoice(text);
      }
      await _tts.speak(text);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {
      // Nothing to stop without a speech engine.
    }
  }
}
