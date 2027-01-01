import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/assistant_voice.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late String engine;
  late int speakResult;
  late Map<String, List<String>> engines;

  setUp(() {
    engine = 'default';
    speakResult = 1;
    engines = {
      'default': ['ru-RU'],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isLanguageAvailable':
          return engines[engine]!.contains(call.arguments);
        case 'getEngines':
          return engines.keys.toList();
        case 'setEngine':
          engine = call.arguments as String;
          return 1;
        case 'speak':
          return speakResult;
        default:
          return 1;
      }
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('another engine is used when the default one has no voice', () async {
    engines = {
      'default': ['en-US'],
      'google': ['ru-RU'],
    };

    expect(await SystemAssistantVoice().speak('Салом'), isTrue);
    expect(engine, 'google');
  });

  test('a phone without a suitable voice is reported', () async {
    engines = {
      'default': ['en-US'],
    };

    expect(await SystemAssistantVoice().speak('Салом'), isFalse);
  });

  test('a sentence the engine refuses is not counted as spoken', () async {
    speakResult = 0;

    expect(await SystemAssistantVoice().speak('Салом'), isFalse);
  });
}
