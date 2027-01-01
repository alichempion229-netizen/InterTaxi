import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../l10n/app_localizations.dart';
import '../services/assistant_voice.dart';
import '../services/clip_voice.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../utils/trip_briefing.dart';
import '../utils/trip_clips.dart';

/// The assistant's picture without its eyes and mouth, which are drawn live.
/// Made from `assets/assistance 2.png`.
const _picture = AssetImage('assets/assistance2_face.png');

const _size = 144.0;

/// Just below the map's SOS button (18 from the top, 48 high).
const _belowSos = EdgeInsets.only(left: 8, top: 74);

const _arrival = Duration(milliseconds: 1300);

Color get _effectColor => dkFg(const Color(0xFF1E88FF));

/// Lets the assistant fly in from the bottom corner to its place under the SOS
/// button. It leaves by itself shortly after it has finished speaking, or when the driver taps outside or closes it.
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
  unawaited(precacheImage(_picture, context));
  final speaker =
      voice ?? (recorded ? ClipAssistantVoice() : SystemAssistantVoice());
  return Navigator.of(context, rootNavigator: true).push<void>(
    _AssistantRoute(
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: _belowSos,
          child: SizedBox(
            width: _size,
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
    ),
  );
}

class _AssistantRoute extends RawDialogRoute<void> {
  _AssistantRoute({required super.pageBuilder})
    : super(
        barrierDismissible: true,
        barrierLabel: tr('Пӯшидан'),
        // Only the assistant is shown, so the screen behind stays as it is.
        barrierColor: Colors.transparent,
        transitionDuration: _arrival,
        transitionBuilder: (context, animation, _, child) =>
            _Arrival(animation: animation, child: child),
      );

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 420);
}

/// Flies in on a curve with a trail of light, lands with a soft bounce and a
/// ripple, and at the end shrinks back into the SOS button.
class _Arrival extends StatefulWidget {
  const _Arrival({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival> {
  /// The part of the time spent in the air.
  static const _flight = .62;

  /// The middle of the assistant and of the SOS button above it.
  static final _home = Offset(
    _belowSos.left + _size / 2,
    _belowSos.top + _size / 2,
  );
  static const _sos = Offset(40, 42);

  /// Where the arrival was when the assistant began to leave.
  double? _leftAt;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    super.dispose();
  }

  void _onStatus(AnimationStatus status) {
    _leftAt = status == AnimationStatus.reverse ? widget.animation.value : null;
  }

  static Offset _path(double t, Size screen) {
    final start = Offset(screen.width * .9, screen.height + _size);
    final bend = Offset(screen.width * 1.05, screen.height * .2);
    final back = 1 - t;
    return start * (back * back) + bend * (2 * back * t) + _home * (t * t);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return FadeTransition(opacity: widget.animation, child: widget.child);
    }
    final screen = MediaQuery.sizeOf(context);
    return AnimatedBuilder(
      animation: widget.animation,
      child: RepaintBoundary(child: widget.child),
      builder: (context, child) {
        final now = widget.animation.value;
        final leftAt = _leftAt;
        final arrived = leftAt ?? now;
        final t = Curves.easeInOutCubic.transform(
          (arrived / _flight).clamp(0.0, 1.0),
        );
        final landed = ((arrived - _flight) / (1 - _flight)).clamp(0.0, 1.0);
        // Pressed flat on landing, then springs back to its shape.
        final spring =
            math.sin(landed * math.pi * 3) * math.exp(-3.5 * landed) * .2;
        final stay = leftAt == null || leftAt == 0
            ? 1.0
            : Curves.easeOutCubic.transform((now / leftAt).clamp(0.0, 1.0));
        final place = Offset.lerp(_sos, _path(t, screen), stay)!;
        final scale = (.3 + .7 * t) * (.15 + .85 * stay);
        return CustomPaint(
          painter: leftAt == null && now < 1
              ? _TrailPainter(t, landed, screen, _effectColor)
              : null,
          child: Opacity(
            opacity: stay,
            child: Transform(
              origin: _home,
              transform:
                  Matrix4.translationValues(
                      place.dx - _home.dx,
                      place.dy - _home.dy,
                      0,
                    )
                    ..rotateZ((1 - t) * -.55)
                    ..scaleByDouble(
                      scale * (1 + spring),
                      scale * (1 - spring),
                      1,
                      1,
                    ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _TrailPainter extends CustomPainter {
  const _TrailPainter(this.t, this.landed, this.screen, this.color);

  final double t;
  final double landed;
  final Size screen;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    if (landed == 0) {
      for (var i = 16; i >= 1; i--) {
        final behind = t - i * .022;
        if (behind <= 0) continue;
        final fade = 1 - i / 17;
        // Sparks drift a little to both sides of the path.
        final side = Offset(math.sin(i * 2.4) * 14, math.cos(i * 1.7) * 14);
        canvas.drawCircle(
          _ArrivalState._path(behind, screen) + side * (1 - fade),
          2 + 11 * fade * (.3 + .7 * t),
          paint..color = color.withValues(alpha: .38 * fade * (1 - t * .6)),
        );
      }
      return;
    }
    paint.style = PaintingStyle.stroke;
    for (final late in const [0.0, .22]) {
      final wave = ((landed - late) / (1 - late)).clamp(0.0, 1.0);
      if (wave == 0 || wave == 1) continue;
      canvas.drawCircle(
        _ArrivalState._home,
        _size * (.42 + .4 * Curves.easeOutCubic.transform(wave)),
        paint
          ..strokeWidth = 5 * (1 - wave) + 1
          ..color = color.withValues(alpha: .5 * (1 - wave)),
      );
    }
  }

  @override
  bool shouldRepaint(_TrailPainter old) => old.t != t || old.landed != landed;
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
    // Let the assistant land before it starts to talk.
    final arrived = Future<void>.delayed(_arrival);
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
      // There are no subtitles, so a silent assistant would explain nothing.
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

/// The InterTaxi assistant. It is never still: it breathes and sways, and while
/// it speaks its eyes open, blink and look around, its mouth moves and rings of
/// sound spread from it.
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
        constraints: const BoxConstraints(maxWidth: _size),
        child: AspectRatio(
          aspectRatio: 1,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.speaking ? 1 : 0),
            duration: const Duration(milliseconds: 250),
            builder: (context, voice, _) => AnimatedBuilder(
              animation: _life,
              child: const RepaintBoundary(
                child: Image(
                  image: _picture,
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
                      painter: _SoundPainter(
                        _life.value,
                        voice,
                        _effectColor,
                      ),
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

/// Rings that spread from behind the assistant while it speaks.
class _SoundPainter extends CustomPainter {
  const _SoundPainter(this.life, this.voice, this.color);

  final double life;
  final double voice;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (voice == 0) return;
    for (final shift in const [0.0, .5]) {
      final wave = (life * 5 + shift) % 1;
      canvas.drawCircle(
        size.center(Offset(0, size.height * .03)),
        size.width * (.44 + .13 * wave),
        Paint()..color = color.withValues(alpha: .3 * (1 - wave) * voice),
      );
    }
  }

  @override
  bool shouldRepaint(_SoundPainter old) =>
      old.life != life || old.voice != voice || old.color != color;
}

/// The glowing eyes and mouth, in the coordinates of the 820x820 cut of the
/// artwork.
class _FacePainter extends CustomPainter {
  const _FacePainter(this.life, this.voice);

  final double life;

  /// 0 silent, 1 speaking.
  final double voice;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 820, size.height / 820);
    final t = life * 2 * math.pi;
    final blink = math.pow(math.max(0, math.cos(t * 2)), 60).toDouble();
    final mouth =
        voice * (.15 + .85 * (math.sin(t * 29) * math.sin(t * 13 + 1)).abs());
    // The eyes look left and right while speaking.
    final look = math.sin(t * 4) * 9 * voice;
    final light = Paint()..color = const Color(0xFFF2FBFF);
    Paint line(Color color, double width) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const glow = Color(0x661E90FF);

    for (final x in const [322.0, 517.0]) {
      if (voice < .5) {
        // Happy closed eyes, as in the artwork.
        final arc = Path()
          ..moveTo(x - 41, 396)
          ..quadraticBezierTo(x, 328, x + 41, 396);
        canvas
          ..drawPath(arc, line(glow, 40))
          ..drawPath(arc, line(light.color, 21));
        continue;
      }
      final eye = Rect.fromCenter(
        center: Offset(x + look, 376),
        width: 60,
        height: 76,
      );
      // The eyelid comes down over the eye and lifts again.
      final lid = eye.top + eye.height * .86 * blink;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(x - 80, lid - 12 * (1 - blink), x + 80, 440))
        ..drawOval(eye, line(glow, 18))
        ..drawOval(eye, light);
      if (blink < .6) {
        canvas.drawCircle(
          Offset(x + look * 1.7 + 6, 372),
          13,
          Paint()..color = const Color(0xFF0B2A6B),
        );
      }
      canvas.restore();
      if (blink > .05) {
        canvas.drawPath(
          Path()
            ..moveTo(eye.left, lid)
            ..quadraticBezierTo(eye.center.dx, lid + 14, eye.right, lid),
          line(light.color.withValues(alpha: blink), 9),
        );
      }
    }

    // A smile when silent, opening with each syllable.
    final half = 38 - mouth * 7;
    final top = 424 - mouth * 4;
    final lips = Path()
      ..moveTo(421 - half, top)
      ..quadraticBezierTo(421, top - mouth * 10, 421 + half, top)
      ..quadraticBezierTo(421, top + 62 + mouth * 24, 421 - half, top)
      ..close();
    canvas
      ..drawPath(lips, line(glow, 16))
      ..drawPath(lips, light);
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.life != life || old.voice != voice;
}
