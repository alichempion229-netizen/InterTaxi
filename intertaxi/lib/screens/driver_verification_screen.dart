import '../widgets/settings_widgets.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_icons.dart';
import '../models/driver_verification.dart';
import '../services/api_service.dart';

class DriverVerificationScreen extends StatefulWidget {
  const DriverVerificationScreen({
    super.key,
    this.onboarding = false,
    this.onApproved,
    this.initialVerification,
  });

  final bool onboarding;
  final VoidCallback? onApproved;
  final DriverVerification? initialVerification;

  @override
  State<DriverVerificationScreen> createState() =>
      _DriverVerificationScreenState();
}

class _DriverVerificationScreenState extends State<DriverVerificationScreen>
    with WidgetsBindingObserver {
  static const blue = Color(0xFF126BFF);
  static const ink = Color(0xFF142033);
  static const muted = Color(0xFF667085);
  static const surface = Color(0xFFF7F9FC);

  final ImagePicker _picker = ImagePicker();
  DriverVerification? _verification;
  Uint8List? _documentImage;
  Uint8List? _selfieImage;
  String _documentType = 'driving_license';
  String? _error;
  bool _loading = true;
  bool _sending = false;
  bool _approvalHandled = false;
  double _progress = 0;
  Timer? _pollTimer;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _verification = widget.initialVerification;
    _loading = widget.initialVerification == null;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) {
          _loadStatus(showLoading: widget.initialVerification == null);
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedulePolling();
  }

  void _schedulePolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (widget.onboarding &&
        _foreground &&
        _verification?.status == DriverVerificationStatus.pending) {
      _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        if (mounted && !_loading && !_sending) _loadStatus(showLoading: false);
      });
    }
  }

  Future<void> _loadStatus({bool showLoading = true}) async {
    if (showLoading && mounted)
      setState(() {
        _loading = true;
        _error = null;
      });
    DriverVerification? result;
    try {
      result = await ApiService.fetchDriverVerification();
    } on DriverVerificationException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
      return;
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Could not check verification status: ${error.runtimeType}. Check sign-in and the backend URL.';
      });
      return;
    }
    final alreadyAcknowledged =
        widget.onboarding &&
        result?.status == DriverVerificationStatus.approved &&
        await _wasApprovalAcknowledged(result!);
    if (!mounted) return;
    setState(() {
      _verification = result;
      _loading = false;
      _error = result == null
          ? tr('Ҳолати санҷиш дастрас нест. Пайвасти серверро санҷед.')
          : null;
    });
    _schedulePolling();
    if (result?.status != DriverVerificationStatus.approved)
      _approvalHandled = false;
    if (alreadyAcknowledged) {
      _approvalHandled = true;
      widget.onApproved?.call();
    }
  }

  String? _approvalKey(DriverVerification verification) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final id = verification.id;
    if (uid == null || uid.isEmpty || id == null || id.isEmpty) return null;
    return 'driver_approval_acknowledged_${uid}_$id';
  }

  Future<bool> _wasApprovalAcknowledged(DriverVerification verification) async {
    final key = _approvalKey(verification);
    if (key == null) return false;
    try {
      return (await SharedPreferences.getInstance()).getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pickImage({required bool isDocument}) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: dkPopup(Colors.white),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _sourceTile(
                AppIcons.photo_camera_rounded,
                tr('Бо камера гирифтан'),
                () => Navigator.pop(context, ImageSource.camera),
              ),
              _sourceTile(
                AppIcons.photo_library_rounded,
                tr('Аз галерея интихоб кардан'),
                () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 88,
        maxWidth: 3000,
        maxHeight: 3000,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        if (isDocument) {
          _documentImage = bytes;
        } else {
          _selfieImage = bytes;
        }
      });
    } catch (_) {
      if (mounted)
        setState(() => _error = tr('Акс интихоб нашуд. Дубора кӯшиш кунед.'));
    }
  }

  Future<void> _submit() async {
    final document = _documentImage;
    final selfie = _selfieImage;
    if (document == null || selfie == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
      _progress = 0;
    });
    final result = await ApiService.submitDriverVerification(
      documentType: _documentType,
      documentImage: document,
      selfieImage: selfie,
      idempotencyKey: ApiService.newIdempotencyKey(),
      onProgress: (progress) {
        if (mounted)
          setState(() => _progress = progress.clamp(0, 1).toDouble());
      },
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (result['ok'] == true) {
      _documentImage = null;
      _selfieImage = null;
      await _loadStatus();
    } else {
      setState(() {
        _error = switch (result['code']?.toString()) {
          'AUTH_REQUIRED' => tr('Барои идомаи дархост ба ҳисоби худ ворид шавед.'),
          'STORAGE_NOT_CONFIGURED' => tr('Анбори аксҳои сервер танзим нашудааст.'),
          'VERIFICATION_PENDING' => tr('Дархости шумо аллакай дар навбат аст.'),
          'ALREADY_APPROVED' => tr('Ҳуҷҷатҳои шумо аллакай тасдиқ шудаанд.'),
          'INVALID_IMAGE' ||
          'IMAGE_TOO_LARGE' => tr('Акс нодуруст ё аз ҳад калон аст.'),
          _ => tr('Дархост фиристода нашуд. Дубора кӯшиш кунед.'),
        };
      });
      await _loadStatus(showLoading: false);
    }
  }

  bool get _canSubmit =>
      !_sending && _documentImage != null && _selfieImage != null;

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _verification?.status;
    final canEdit =
        widget.onboarding &&
        (status == DriverVerificationStatus.notSubmitted ||
            status == DriverVerificationStatus.rejected);
    final waiting =
        widget.onboarding && status == DriverVerificationStatus.pending;
    final approved =
        widget.onboarding && status == DriverVerificationStatus.approved;
    final rejected =
        widget.onboarding && status == DriverVerificationStatus.rejected;
    final Widget content;
    if (_loading) {
      content = Center(child: CircularProgressIndicator(color: dkFg(blue)));
    } else if (waiting) {
      content = _reviewStateScreen(
        icon: Icons.hourglass_top_rounded,
        title: tr('Дархости шумо фиристода шуд'),
        body:
            tr('Ҳуҷҷатҳои шумо дар санҷиш қарор доранд. Мутахассисони мо дар давоми 24 соат ҷавоб медиҳанд. Лутфан интизор шавед.'),
        iconColor: dkFg(Color(0xFFB7791F)),
        buttonText: tr('Навсозии ҳолат'),
        onPressed: _loadStatus,
        showProgress: _loading,
      );
    } else if (rejected) {
      content = _reviewStateScreen(
        icon: Icons.info_outline_rounded,
        title: tr('Дархост рад шуд'),
        body: tr('Лутфан ҳуҷҷатҳоро дуруст гирифта, аз нав равон кунед.'),
        reason: _verification?.reason,
        iconColor: dkFg(Color(0xFFD64545)),
        buttonText: tr('Аз нав равон кардан'),
        buttonIcon: Icons.replay_rounded,
        onPressed: () => setState(() {
          _verification = const DriverVerification(
            status: DriverVerificationStatus.notSubmitted,
          );
          _documentImage = null;
          _selfieImage = null;
          _error = null;
        }),
      );
    } else if (approved) {
      content = _reviewStateScreen(
        icon: Icons.verified_rounded,
        title: tr('Дархости шумо қабул шуд'),
        body: '',
        iconColor: dkFg(Color(0xFF218653)),
        buttonText: tr('Идома додан'),
        buttonIcon: Icons.arrow_forward_rounded,
        onPressed: _continueAfterApproval,
      );
    } else {
      content = RefreshIndicator(
        color: dkFg(blue),
        onRefresh: _loadStatus,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            20,
            widget.onboarding ? 24 : 12,
            20,
            32,
          ),
          children: [
            if (widget.onboarding) SettingsEntrance(order: 0, child: _hero()),
            if (_error != null) ...[
              const SizedBox(height: 18),
              _message(
                _error!,
                const Color(0xFFFFF1F1),
                const Color(0xFFD64545),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _loading ? null : _loadStatus,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(tr('Аз нав санҷидани ҳолат')),
                ),
              ),
            ],
            if (waiting) ...[
              const SizedBox(height: 12),
              _message(
                tr('Лутфан интизор шавед, ҳуҷҷатҳои шумо санҷида мешаванд.'),
                const Color(0xFFFFF8E8),
                const Color(0xFFB7791F),
              ),
            ],
            if (approved) ...[
              const SizedBox(height: 12),
              _message(
                tr('Санҷиш бомуваффақият анҷом ёфт. Акнун метавонед барнома эълон кунед.'),
                const Color(0xFFEAF8F0),
                const Color(0xFF218653),
              ),
            ],
            if (status == DriverVerificationStatus.rejected) ...[
              const SizedBox(height: 12),
              _message(
                tr('Дархости шумо рад шуд.'),
                const Color(0xFFFFF1F1),
                const Color(0xFFD64545),
              ),
              if (_verification?.reason?.isNotEmpty == true) ...[
                const SizedBox(height: 8),
                _message(
                  tr('Сабаби рад: {reason}', {'reason': _verification!.reason}),
                  Colors.white,
                  muted,
                ),
              ],
            ],
            if (canEdit) ...[const SizedBox(height: 18), _form()],
            if (status == DriverVerificationStatus.notSubmitted &&
                !widget.onboarding) ...[
              const SizedBox(height: 18),
              _message(
                tr('Ҳуҷҷатҳои худро барои тасдиқ фиристед.'),
                Colors.white,
                muted,
              ),
            ],
          ],
        ),
      );
    }

    return PopScope(
      canPop: !widget.onboarding,
      child: Scaffold(
        backgroundColor: dkPage(Color(0xFFF4F8FF)),
        extendBodyBehindAppBar: true,
        appBar: widget.onboarding
            ? null
            : AppBar(
                title: Text(
                  tr('Тасдиқи ронанда'),
                  style: TextStyle(color: dkFg(ink), fontWeight: FontWeight.w800),
                ),
                backgroundColor: Colors.transparent,
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                actions: [
                  IconButton(
                    onPressed: _loading ? null : _loadStatus,
                    icon: Icon(AppIcons.refresh_rounded, color: dkFg(ink)),
                  ),
                ],
              ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: Image.asset(dkAsset('assets/background all.png'), fit: BoxFit.cover),
            ),
            const Positioned.fill(child: SnowLayer()),
            Positioned.fill(
              child: Padding(
                padding: EdgeInsets.only(
                  top: widget.onboarding
                      ? 0
                      : MediaQuery.paddingOf(context).top + kToolbarHeight,
                ),
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _continueAfterApproval() async {
    if (_approvalHandled) return;
    final verification = _verification;
    final key = verification == null ? null : _approvalKey(verification);
    if (key != null) {
      try {
        await (await SharedPreferences.getInstance()).setBool(key, true);
      } catch (_) {
        // Continue into the driver app even if local storage is unavailable.
      }
    }
    if (!mounted) return;
    _approvalHandled = true;
    if (widget.onApproved != null) {
      widget.onApproved!.call();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Widget _reviewStateScreen({
    required IconData icon,
    required String title,
    required String body,
    required Color iconColor,
    required String buttonText,
    required VoidCallback? onPressed,
    IconData buttonIcon = Icons.refresh_rounded,
    String? reason,
    bool showProgress = false,
  }) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 430),
        child: SettingsEntrance(order: 0, child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: dkBg(Colors.white),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A172033),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 116,
                height: 116,
                decoration: BoxDecoration(
                  color: dkBg(iconColor.withValues(alpha: .10)),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 64, color: dkFg(iconColor)),
              ),
              const SizedBox(height: 28),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: dkFg(ink),
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (body.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  body,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: dkFg(muted),
                    fontSize: 16,
                    height: 1.55,
                  ),
                ),
              ],
              if (reason?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 16),
                _message(reason!.trim(), Colors.white, muted),
              ],
              const SizedBox(height: 28),
              OutlinedButton.icon(
                onPressed: onPressed,
                icon: showProgress
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(buttonIcon),
                label: Text(buttonText),
                style: OutlinedButton.styleFrom(
                  foregroundColor: dkFg(blue),
                  side: BorderSide(color: dkLine(blue.withValues(alpha: .35))),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
        )),
      ),
    ),
  );

  Widget _hero() {
    final completed =
        (_documentImage != null ? 1 : 0) + (_selfieImage != null ? 1 : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: dkBg(blue.withValues(alpha: .1)),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(AppIcons.badge_rounded, color: dkFg(blue), size: 25),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                tr('Тасдиқи профил'),
                style: TextStyle(
                  color: dkFg(ink),
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          tr('Барои фаъол кардани ҳисоби ронанда ду аксро бор кунед.'),
          style: TextStyle(color: dkFg(muted), fontSize: 15, height: 1.45),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: dkBg(Colors.white),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0D15233D),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              SizedBox(
                width: 42,
                height: 42,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: completed / 2,
                      strokeWidth: 4,
                      backgroundColor: dkBg(Color(0xFFE8EDF5)),
                      color: dkFg(blue),
                    ),
                    Text(
                      '$completed/2',
                      style: TextStyle(
                        color: dkFg(ink),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Text(
                  tr('Ҳуҷҷатҳои зарурӣ'),
                  style: TextStyle(color: dkFg(ink), fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                completed == 2 ? tr('Омода') : tr('Қадами {completed} аз 2', {'completed': completed}),
                style: TextStyle(color: dkFg(muted), fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _message(String text, Color background, Color foreground) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: dkBg(background),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: dkEdge(foreground.withValues(alpha: .14))),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: dkFg(foreground),
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _form() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsEntrance(order: 1, child: _documentCard(
        '01',
        AppIcons.badge_rounded,
        tr('Шаҳодатномаи ронандагӣ'),
        _documentImage,
        () => _pickImage(isDocument: true),
      )),
      const SizedBox(height: 14),
      SettingsEntrance(order: 2, child: _documentCard(
        '02',
        AppIcons.person_rounded,
        tr('Селфии ронанда'),
        _selfieImage,
        () => _pickImage(isDocument: false),
      )),
      if (_sending) ...[
        const SizedBox(height: 18),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: _progress > 0 ? _progress : null,
            minHeight: 7,
            backgroundColor: dkBg(Color(0xFFE5EBF5)),
            color: dkFg(blue),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _progress > 0
              ? tr('Фиристодан {v}%', {'v': (_progress * 100).round()})
              : tr('Омодасозии аксҳо…'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: dkFg(muted),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
      const SizedBox(height: 20),
      SettingsEntrance(order: 3, child: SizedBox(
        height: 56,
        child: FilledButton.icon(
          onPressed: _canSubmit ? _submit : null,
          icon: Icon(
            _sending
                ? AppIcons.refresh_rounded
                : AppIcons.arrow_forward_rounded,
            size: 20,
          ),
          label: Text(_sending ? tr('Фиристода мешавад…') : tr('Фиристодани ҳуҷҷатҳо')),
          style: FilledButton.styleFrom(
            backgroundColor: dkBg(blue),
            disabledBackgroundColor: dkBg(Color(0xFFDCE4F1)),
            foregroundColor: dkOn(Colors.white),
            disabledForegroundColor: dkFg(Color(0xFF8B98AC)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      )),
    ],
  );

  Widget _documentCard(
    String step,
    IconData icon,
    String title,
    Uint8List? image,
    VoidCallback onTap,
  ) {
    final hasImage = image != null;
    return Material(
      color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: _sending ? null : onTap,
        borderRadius: BorderRadius.circular(22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: dkLine(hasImage
                  ? blue.withValues(alpha: .55)
                  : blue.withValues(alpha: .22)),
              width: hasImage ? 1.5 : 1.2,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0D15233D),
                blurRadius: 20,
                offset: Offset(0, 9),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: dkBg(blue.withValues(alpha: .1)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: dkFg(blue), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        color: dkFg(ink),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    step,
                    style: TextStyle(
                      color: dkFg(Color(0xFF8FA5C4)),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                child: hasImage
                    ? ClipRRect(
                        key: const ValueKey('preview'),
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox(
                          height: 156,
                          width: double.infinity,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.memory(image, fit: BoxFit.cover),
                              Positioned(
                                right: 10,
                                bottom: 10,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: dkBg(Colors.white.withValues(alpha: .94)),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        AppIcons.check_circle_rounded,
                                        color: dkFg(Color(0xFF218653)),
                                        size: 16,
                                      ),
                                      SizedBox(width: 6),
                                      Text(
                                        tr('Иваз кардан'),
                                        style: TextStyle(
                                          color: dkFg(ink),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : Container(
                        key: const ValueKey('empty'),
                        height: 94,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: dkBg(surface),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: dkEdge(blue.withValues(alpha: .28)),
                            width: 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(AppIcons.add_rounded, color: dkFg(blue), size: 20),
                            SizedBox(width: 9),
                            Text(
                              tr('Барои бор кардан ламс кунед'),
                              style: TextStyle(
                                color: dkFg(blue),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _sourceTile(IconData icon, String title, VoidCallback onTap) =>
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: Icon(icon, color: dkFg(blue), size: 23),
        title: Text(
          title,
          style: TextStyle(
            color: dkFg(ink),
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        onTap: onTap,
      );
}
