import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../l10n/app_localizations.dart';
import '../services/assistant_voice.dart';
import '../services/clip_voice.dart';
import '../services/weather_service.dart';
import '../utils/trip_briefing.dart';
import '../utils/trip_clips.dart';

/// The car's picture, decoded near the size it is shown at.
const _carPicture = ResizeImage(
  AssetImage('assets/assistent_face.png'),
  width: 540,
);

/// Just below the map's SOS button (18 from the top, 48 high).
const _belowSos = EdgeInsets.only(left: 8, top: 74);

/// Raises the car assistant from the bottom edge. It leaves by itself shortly
/// after it has finished speaking, or when the driver taps outside or closes it.
Future<void> showTripAssistant(
  BuildContext context, {
  required String from,
  required String to,
  required double distanceKm,
  required int durationMinutes,
  LatLng? destination,
  AssistantVoice? voice,
  Future<Weather?> Function(LatLng point) weather = fetchWeather,
}) {
  // Phones rarely read Tajik well, so Tajik uses the recorded voice.
  final recorded =
      voice == null &&
      AppLocalizations.language.value == 'tg' &&
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  unawaited(precacheImage(_carPicture, context));
  final speaker =
      voice ?? (recorded ? ClipAssistantVoice() : SystemAssistantVoice());
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: tr('Пӯшидан'),
    // Only the car is shown, so the screen behind it stays as it is.
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 900),
    pageBuilder: (context, _, _) => Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: _belowSos,
        child: SizedBox(
          width: 180,
          child: TripAssistantSheet(
            voice: speaker,
            briefing: () async {
              if (recorded) {
                return tripClips(
                  destination: to,
                  durationMinutes: durationMinutes,
                  now: DateTime.now(),
                  available: await ClipAssistantVoice.available(),
                );
              }
              final now = destination == null
                  ? null
                  : await weather(destination);
              return tripBriefing(
                from: from,
                to: to,
                distanceKm: distanceKm,
                durationMinutes: durationMinutes,
                hour: DateTime.now().hour,
                minute: DateTime.now().minute,
                weather: now,
              );
            },
          ),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      // Drives up from under the screen to its place. Only a move, no fading,
      // so that it stays smooth over the map.
      final drive = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final distance = MediaQuery.sizeOf(context).height;
      return AnimatedBuilder(
        animation: drive,
        child: RepaintBoundary(child: child),
        builder: (context, car) => Transform.translate(
          offset: Offset(0, (1 - drive.value) * distance),
          child: car,
        ),
      );
    },
  );
}

class TripAssistantSheet extends StatefulWidget {
  final AssistantVoice voice;
  final Future<List<String>> Function() briefing;

  const TripAssistantSheet({
    super.key,
    required this.voice,
    required this.briefing,
  });

  @override
  State<TripAssistantSheet> createState() => _TripAssistantSheetState();
}

class _TripAssistantSheetState extends State<TripAssistantSheet> {
  bool _speaking = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  bool get _leaving =>
      _closed || !mounted || ModalRoute.of(context)?.isCurrent == false;

  Future<void> _run() async {
    // Let the car arrive before it starts to talk.
    final arrived = Future<void>.delayed(const Duration(milliseconds: 800));
    final sentences = await widget.briefing();
    await arrived;
    for (final sentence in sentences) {
      if (_leaving) return;
      final spoken = await widget.voice.speak(
        sentence,
        onStart: () {
          if (!_leaving) setState(() => _speaking = true);
        },
      );
      if (!mounted || _leaving) return;
      setState(() => _speaking = false);
      // There are no subtitles, so a silent car would explain nothing.
      if (!spoken) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Дар телефон овози тоҷикӣ ё русӣ нест. Онро дар танзимоти «Text-to-speech» насб кунед.',
              ),
            ),
            duration: const Duration(seconds: 8),
          ),
        );
        break;
      }
    }
    await Future<void>.delayed(const Duration(seconds: 4));
    if (mounted && !_leaving) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(widget.voice.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${tr('Ёрдамчии InterTaxi')}. ${tr('Пӯшидан')}',
    child: GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: TalkingCar(speaking: _speaking),
    ),
  );
}

/// The InterTaxi car. It is never still: it breathes and sways, and while it
/// speaks its eyes open and look around and its mouth moves.
class TalkingCar extends StatefulWidget {
  final bool speaking;

  const TalkingCar({super.key, required this.speaking});

  @override
  State<TalkingCar> createState() => _TalkingCarState();
}

class _TalkingCarState extends State<TalkingCar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _life = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Respect the phone's "remove animations" setting.
    if (MediaQuery.disableAnimationsOf(context)) {
      _life.stop();
    } else if (!_life.isAnimating) {
      _life.repeat();
    }
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: AspectRatio(
          aspectRatio: 1.5,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.speaking ? 1 : 0),
            duration: const Duration(milliseconds: 250),
            builder: (context, voice, _) => AnimatedBuilder(
              animation: _life,
              child: const RepaintBoundary(
                child: Image(
                  image: _carPicture,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.medium,
                ),
              ),
              builder: (context, picture) {
                final t = _life.value * 2 * math.pi;
                // Every wave is a whole number of turns, so the loop has no
                // jump.
                return Transform.translate(
                  offset: Offset(
                    0,
                    math.sin(t * 3) * 4 + math.sin(t * 17) * 2 * voice,
                  ),
                  child: Transform.rotate(
                    angle: math.sin(t * 2) * .02,
                    child: CustomPaint(
                      foregroundPainter: _FacePainter(_life.value, voice),
                      child: picture,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// The glowing eyes and mouth, in the coordinates of the 1536x1024 artwork.
class _FacePainter extends CustomPainter {
  const _FacePainter(this.life, this.voice);

  final double life;

  /// 0 silent, 1 speaking.
  final double voice;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 1536, size.height / 1024);
    final t = life * 2 * math.pi;
    final blink = math.pow(math.max(0, math.cos(t * 2)), 80).toDouble();
    final mouth =
        voice * (.15 + .85 * (math.sin(t * 29) * math.sin(t * 13 + 1)).abs());
    // The eyes look left and right while speaking.
    final look = math.sin(t * 4) * 14 * voice;
    final light = Paint()..color = const Color(0xFFF2FBFF);
    Paint line(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final glow = line(const Color(0x661E90FF), 30);

    void shine(Path path) {
      canvas.drawPath(path, glow);
      canvas.drawPath(path, light);
    }

    for (final x in const [586.0, 952.0]) {
      if (voice < .5) {
        // Happy closed eyes, as in the artwork.
        final arc = Path()
          ..moveTo(x - 68, 466)
          ..quadraticBezierTo(x, 386, x + 68, 466);
        canvas.drawPath(arc, line(const Color(0x661E90FF), 66));
        canvas.drawPath(arc, line(light.color, 36));
      } else {
        final height = math.max(14.0, 108 * (1 - blink));
        shine(
          Path()..addOval(
            Rect.fromCenter(
              center: Offset(x + look, 444),
              width: 88,
              height: height,
            ),
          ),
        );
        if (blink < .5) {
          canvas.drawCircle(
            Offset(x + look * 1.6 + 14, 428),
            14,
            Paint()..color = const Color(0xFF0B2A6B),
          );
        }
      }
    }

    // A smile when silent, opening with each syllable.
    final half = 60 - mouth * 14;
    final top = 486 - mouth * 8;
    shine(
      Path()
        ..moveTo(770 - half, top)
        ..quadraticBezierTo(770, top - mouth * 24, 770 + half, top)
        ..quadraticBezierTo(770, top + 80 + mouth * 80, 770 - half, top)
        ..close(),
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.life != life || old.voice != voice;
}
