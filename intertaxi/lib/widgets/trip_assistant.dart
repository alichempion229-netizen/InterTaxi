import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../l10n/app_localizations.dart';
import '../services/assistant_voice.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../utils/trip_briefing.dart';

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
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: tr('Пӯшидан'),
  barrierColor: const Color(0x40000000),
  transitionDuration: const Duration(milliseconds: 750),
  pageBuilder: (context, _, _) => Align(
    alignment: Alignment.bottomCenter,
    child: TripAssistantSheet(
      voice: voice ?? SystemAssistantVoice(),
      briefing: () async {
        final now = destination == null ? null : await weather(destination);
        return tripBriefing(
          from: from,
          to: to,
          distanceKm: distanceKm,
          durationMinutes: durationMinutes,
          hour: DateTime.now().hour,
          weather: now,
        );
      },
    ),
  ),
  transitionBuilder: (context, animation, _, child) {
    // Rises from under the screen, overshoots a little and settles.
    final rise = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(rise),
      child: FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: child,
      ),
    );
  },
);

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
  String _sentence = '';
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
      setState(() {
        _sentence = sentence;
        _speaking = true;
      });
      final spoken = await widget.voice.speak(sentence);
      // Without a voice the words stay long enough to be read.
      if (!spoken) {
        await Future<void>.delayed(
          Duration(milliseconds: 900 + sentence.length * 45),
        );
      }
    }
    if (_leaving) return;
    setState(() => _speaking = false);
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
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Material(
        color: dkBg(Colors.white),
        elevation: 16,
        shadowColor: const Color(0x552563EB),
        borderRadius: BorderRadius.circular(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TalkingCar(speaking: _speaking),
                    const SizedBox(height: 6),
                    Text(
                      tr('Ёрдамчии InterTaxi'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: dkFg(const Color(0xFF2563EB)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 78,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, .25),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: Center(
                          key: ValueKey(_sentence),
                          child: Text(
                            _sentence,
                            textAlign: TextAlign.center,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                              color: dkFg(const Color(0xFF142033)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: IconButton(
                  tooltip: tr('Пӯшидан'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    Icons.close_rounded,
                    color: dkFg(const Color(0xFF6B7280)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A soft, glowing car with a face. It is never still: it breathes, sways and
/// blinks, and its mouth moves while it speaks.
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
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: widget.speaking ? 1 : 0),
        duration: const Duration(milliseconds: 250),
        builder: (context, voice, _) => CustomPaint(
          size: const Size(220, 150),
          painter: _CarPainter(_life, voice),
        ),
      ),
    ),
  );
}

class _CarPainter extends CustomPainter {
  _CarPainter(this.life, this.voice) : super(repaint: life);

  final Animation<double> life;

  /// 0 silent, 1 speaking.
  final double voice;

  @override
  void paint(Canvas canvas, Size size) {
    final t = life.value * 2 * math.pi;
    final middle = Offset(size.width / 2, size.height / 2);
    // Every wave is a whole number of turns, so the loop has no jump.
    final bob = math.sin(t * 3) * 3 + math.sin(t * 17) * 1.5 * voice;
    final sway = math.sin(t * 2) * .025;
    final blink = math.pow(math.max(0, math.cos(t * 2)), 80).toDouble();
    final mouth =
        voice *
        (.25 + .75 * (math.sin(t * 29) * math.sin(t * 13 + 1)).abs());

    Paint soft(Color color, double blur) => Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

    // The glow behind the car swells with its voice.
    canvas.drawCircle(
      middle,
      52 + math.sin(t * 4) * 4 + mouth * 14,
      soft(const Color(0xFF38BDF8).withValues(alpha: .35), 28),
    );
    // Sound ripples.
    if (voice > 0) {
      for (var i = 0; i < 3; i++) {
        final phase = (life.value * 5 + i / 3) % 1;
        canvas.drawCircle(
          middle,
          58 + phase * 46,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(
              0xFF2563EB,
            ).withValues(alpha: (1 - phase) * .35 * voice),
        );
      }
    }
    // The shadow shrinks as the car rises.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(middle.dx, middle.dy + 56),
        width: 112 + bob * 2,
        height: 12,
      ),
      soft(const Color(0x33000000), 6),
    );

    canvas.save();
    canvas.translate(middle.dx, middle.dy + bob);
    canvas.rotate(sway);

    RRect box(double x, double y, double width, double height, double round) =>
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: width, height: height),
          Radius.circular(round),
        );

    final wheel = Paint()..color = const Color(0xFF1E293B);
    canvas.drawRRect(box(-42, 40, 24, 24, 8), wheel);
    canvas.drawRRect(box(42, 40, 24, 24, 8), wheel);

    final body = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF60A5FA), Color(0xFF1D4ED8)],
      ).createShader(const Rect.fromLTWH(-66, -46, 132, 90));
    // A blurred copy underneath gives the soft edge.
    final halo = soft(const Color(0x991D4ED8), 9);
    final cabin = box(0, -19, 92, 58, 26);
    final chassis = box(0, 13, 132, 50, 22);
    canvas.drawRRect(cabin, halo);
    canvas.drawRRect(chassis, halo);
    canvas.drawRRect(cabin, body);
    canvas.drawRRect(chassis, body);

    // Windscreen with two eyes that look around.
    canvas.drawRRect(
      box(0, -21, 74, 34, 15),
      Paint()..color = const Color(0xFFE0F2FE),
    );
    final look = math.sin(t) * 3;
    final ink = Paint()..color = const Color(0xFF0F172A);
    for (final x in const [-17.0, 17.0]) {
      final open = math.max(1.5, 15 * (1 - blink));
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x + look, -21), width: 11, height: open),
        ink,
      );
      if (blink < .5) {
        canvas.drawCircle(
          Offset(x + look + 2, -24),
          2,
          Paint()..color = Colors.white,
        );
      }
    }

    // Headlights pulse like breathing.
    for (final x in const [-48.0, 48.0]) {
      canvas.drawCircle(
        Offset(x, 9),
        10,
        soft(
          const Color(0xFFFDE68A).withValues(alpha: .6 + .3 * math.sin(t * 5)),
          6,
        ),
      );
      canvas.drawCircle(
        Offset(x, 9),
        6.5,
        Paint()..color = const Color(0xFFFEF9C3),
      );
    }

    // The mouth: a smile when silent, opening with each syllable.
    canvas.drawRRect(box(0, 19, 40 - mouth * 8, 6 + mouth * 17, 12), ink);
    if (mouth > .35) {
      canvas.drawRRect(
        box(0, 19 + mouth * 6, 18, mouth * 5, 4),
        Paint()..color = const Color(0xFFFB7185),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CarPainter old) => old.voice != voice;
}
