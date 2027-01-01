import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../l10n/app_localizations.dart';
import '../utils/trip_briefing.dart';

/// Reads the assistant's sentences aloud.
abstract class AssistantVoice {
  /// Completes when the sentence has been said. False when this phone has no
  /// voice that can say it. [onStart] is called once it can be heard.
  Future<bool> speak(String sentence, {VoidCallback? onStart});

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
    _language = await _pick(wanted) ?? await _pickFromOtherEngines(wanted);
    await _tts.setSpeechRate(0.45);
    await _tts.setPitch(1.05);
    await _tts.awaitSpeakCompletion(true);
    _ready = true;
    return _language;
  }

  /// The first of [wanted] that the current speech engine can read.
  Future<String?> _pick(List<String> wanted) async {
    for (final language in wanted) {
      if (await _tts.isLanguageAvailable(language) == true) {
        await _tts.setLanguage(language);
        return language;
      }
    }
    return null;
  }

  /// A phone's default engine may lack the voice that another one has.
  Future<String?> _pickFromOtherEngines(List<String> wanted) async {
    try {
      for (final engine in await _tts.getEngines as List) {
        await _tts.setEngine(engine as String);
        final language = await _pick(wanted);
        if (language != null) return language;
      }
    } catch (_) {
      // Only Android lets an app choose the engine.
    }
    return null;
  }

  @override
  Future<bool> speak(String sentence, {VoidCallback? onStart}) async {
    try {
      final language = await _prepare();
      if (language == null) return false;
      var text = sentence;
      if (AppLocalizations.language.value == 'tg') {
        text = spellNumbers(text);
        if (language == 'ru-RU') text = forRussianVoice(text);
      }
      _tts.setStartHandler(() => onStart?.call());
      // The engine answers 0 when it refuses the sentence.
      return await _tts.speak(text) != 0;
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
