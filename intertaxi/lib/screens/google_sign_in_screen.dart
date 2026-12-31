import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/widgets/settings_widgets.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleSignInScreen extends StatefulWidget {
  final Future<void> Function() onSignedIn;

  const GoogleSignInScreen({super.key, required this.onSignedIn});

  @override
  State<GoogleSignInScreen> createState() => _GoogleSignInScreenState();
}

class _GoogleSignInScreenState extends State<GoogleSignInScreen> {
  static final Future<void> _googleSignInInitialization =
      GoogleSignIn.instance.initialize();

  bool _isSigningIn = false;

  Future<void> _signIn() async {
    if (_isSigningIn) return;
    setState(() => _isSigningIn = true);
    try {
      await _googleSignInInitialization;
      final googleUser = await GoogleSignIn.instance.authenticate();
      final googleAuth = googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        idToken: googleAuth.idToken,
      );
      await FirebaseAuth.instance.signInWithCredential(credential);
      await widget.onSignedIn();
    } on GoogleSignInException catch (error) {
      // Android also reports a rejected signing key as "canceled", so it must
      // not be ignored.
      debugPrint('Google sign-in failed: $error');
      _showError(
        tr('Воридшавӣ бо Google анҷом наёфт ({code}). Бори дигар кӯшиш кунед.', {
          'code': error.code.name,
        }),
      );
    } on FirebaseAuthException catch (error) {
      debugPrint('Firebase sign-in failed: ${error.code} ${error.message}');
      _showError(error.message ?? tr('Воридшавӣ бо Google муваффақ нашуд.'));
    } catch (error, stack) {
      debugPrint('Sign-in failed: $error\n$stack');
      _showError(tr('Хатои воридшавӣ: {error}', {'error': error}));
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: dkBg(Colors.red.shade700),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: dkIconBrightness,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: dkIconBrightness,
      ),
      child: Scaffold(
        backgroundColor: dkPage(Color(0xFFF3F8FF)),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final compact = size.height < 700;
            final logoSize = compact ? 122.0 : 144.0;
            return Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: dkSignInColors(const [Color(0xFFFFFFFF), Color(0xFFF3F8FF)]),
                ),
              ),
              child: SnowBackdrop(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: SizedBox(
                          height: size.width * 1.15 * (369 / 852),
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.bottomCenter,
                              minWidth: size.width * 1.15,
                              maxWidth: size.width * 1.15,
                              minHeight: size.width * 1.15 * (369 / 852),
                              maxHeight: size.width * 1.15 * (369 / 852),
                              child: dkSilhouette(Image.asset(
                                'assets/images/skyline.png',
                                width: size.width * 1.15,
                                height: size.width * 1.15 * (369 / 852),
                                fit: BoxFit.fitWidth,
                                alignment: Alignment.bottomCenter,
                                errorBuilder: (context, error, stackTrace) =>
                                    SizedBox(
                                      width: size.width * 1.15,
                                      height: size.width * 1.15 * (369 / 852),
                                    ),
                              )),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(painter: _TopWavePainter()),
                      ),
                    ),
                    SafeArea(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(
                          children: [
                            const Spacer(flex: 27),
                            SettingsEntrance(order: 0, child: Container(
                              width: logoSize,
                              height: logoSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(40),
                                boxShadow: [
                                  BoxShadow(
                                    color: dkShadow(Color(0x1A0B6BFF)),
                                    blurRadius: 24,
                                    offset: Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(40),
                                child: Image.asset(
                                  'assets/icon.png',
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Icon(
                                        Icons.local_taxi_rounded,
                                        size: 72,
                                        color: dkFg(Color(0xFF1769E0)),
                                      ),
                                ),
                              ),
                            )),
                            const SizedBox(height: 8),
                            SettingsEntrance(order: 1, child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: tr('Хуш омадед ба\n'),
                                    style: TextStyle(color: dkFg(Color(0xFF0B1B3F))),
                                  ),
                                  TextSpan(
                                    text: 'InterTaxi',
                                    style: TextStyle(color: dkFg(Color(0xFF0A6CFF))),
                                  ),
                                ],
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                height: 1.15,
                              ),
                            )),
                            SizedBox(height: compact ? 14 : 20),
                            SettingsEntrance(order: 2, child: Text(
                              tr('Бо Google ворид шавед,\nто идома дихед'),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: dkFg(Color(0xFF5B6B8C)),
                                fontSize: compact ? 15 : 16,
                                fontWeight: FontWeight.w400,
                                height: 1.4,
                              ),
                            )),
                            SizedBox(height: compact ? 24 : 28),
                            SettingsEntrance(order: 3, child: SizedBox(
                              height: 56,
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _isSigningIn ? null : _signIn,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: dkBg(Color(0xFF0B6BFF)),
                                  disabledBackgroundColor: dkBg(Color(
                                    0xFF0B6BFF,
                                  )),
                                  foregroundColor: dkOn(Colors.white),
                                  elevation: 12,
                                  shadowColor: dkShadow(Color(0x400B6BFF)),
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                ),
                                child: _isSigningIn
                                    ? SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: dkOn(Colors.white),
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: dkBg(Colors.white),
                                              shape: BoxShape.circle,
                                            ),
                                            alignment: Alignment.center,
                                            child: ClipOval(
                                              child: Image.asset(
                                                'assets/images/google_g.png',
                                                width: 34,
                                                height: 34,
                                                fit: BoxFit.contain,
                                                errorBuilder: (
                                                  context,
                                                  error,
                                                  stackTrace,
                                                ) => Text(
                                                  'G',
                                                  style: TextStyle(
                                                    color: dkOn(Color(0xFF4285F4)),
                                                    fontSize: 28,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          Container(
                                            width: 1,
                                            height: 28,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                            ),
                                            color: dkBg(Colors.white.withValues(
                                              alpha: .4,
                                            )),
                                          ),
                                          Flexible(
                                            child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: Text(
                                                tr('Бо Google идома дихед'),
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            )),
                            const Spacer(flex: 53),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TopWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = dkBg(const Color(0xFFDCE9FB)).withValues(alpha: .55);
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width * .43, 0)
      ..cubicTo(
        size.width * .34,
        size.height * .12,
        size.width * .12,
        size.height * .14,
        0,
        size.height * .265,
      )
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
