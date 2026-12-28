import 'package:intertaxi/widgets/snow_overlay.dart';
import 'dart:async';
import 'package:intertaxi/app_icons.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/intertaxi_models.dart' as models;
import '../services/api_service.dart';
import '../services/driver_car_info.dart';
import '../widgets/city_selection_modal.dart';
import '../data/tajik_location_coordinates.dart';
import '../utils/route_metrics.dart';
import '../theme/app_theme.dart';

/// InterTaxi Create Order Screen
/// Allows drivers to create new ride orders
class CreateOrderScreen extends StatefulWidget {
  final String driverName;
  final String driverPhone;

  const CreateOrderScreen({
    super.key,
    required this.driverName,
    required this.driverPhone,
  });

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _pickupController = TextEditingController();
  final _destinationController = TextEditingController();
  final _priceController = TextEditingController();
  final _notesController = TextEditingController();

  int _seats = 3;
  DateTime? _departureTime;
  bool _isLoading = false;
  bool _routeDurationApproximate = false;
  late final AnimationController _publishAnimationController;

  final List<String> _locations = tajikCities;

  @override
  void dispose() {
    _publishAnimationController.dispose();
    _pickupController.dispose();
    _destinationController.dispose();
    _priceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _publishAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  Future<int> _calculateDurationMinutes() async {
    final from = locationCoordinatesFor(_pickupController.text);
    final to = locationCoordinatesFor(_destinationController.text);
    if (from == null || to == null) return 0;

    try {
      final uri = Uri.https(
        'router.project-osrm.org',
        '/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        {'overview': 'false'},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final metrics = RouteMetrics.fromOsrm(
          data,
          straightLineMeters: const Distance().as(
            LengthUnit.Kilometer, from, to,
          ) * 1000,
        );
        _routeDurationApproximate = false;
        return (metrics.durationSeconds / 60).round();
      }
    } catch (_) {
      // Use a conservative local estimate if routing is temporarily offline.
    }

    final estimate = RouteMetrics.estimate(
      const Distance().as(LengthUnit.Kilometer, from, to) * 1000,
    );
    _routeDurationApproximate = true;
    return (estimate.durationSeconds / 60).round().clamp(1, 24 * 60).toInt();
  }

  Future<void> _selectDepartureTime() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0066FF),
              onPrimary: Colors.white,
              surface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      final TimeOfDay? time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
        builder: (context, child) {
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: const ColorScheme.light(
                primary: Color(0xFF0066FF),
                onPrimary: Colors.white,
                surface: Colors.white,
              ),
            ),
            child: child!,
          );
        },
      );

      if (time != null) {
        setState(() {
          _departureTime = DateTime(
            picked.year,
            picked.month,
            picked.day,
            time.hour,
            time.minute,
          );
        });
      }
    }
  }

  Future<void> _handleCreateOrder() async {
    if (_pickupController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан макони оғозро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_destinationController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан макони таъинотро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_priceController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан нархро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_departureTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан вақти рафтанро интихоб кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    _publishAnimationController.repeat();

    try {
      final prefs = await SharedPreferences.getInstance();
      final durationTotalMinutes = await _calculateDurationMinutes();
      if (durationTotalMinutes <= 0) {
        throw Exception('Давомнокии масир муайян карда нашуд');
      }
      if (_routeDurationApproximate && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            'Тақрибан: ${_formatDuration(durationTotalMinutes)} (масир дастрас нест)',
          )),
        );
      }
      var carInfo = await loadDriverCarInfo();
      if (carInfo.color.trim().isEmpty) {
        final shouldChooseColor = await _showMissingCarColorDialog();
        if (shouldChooseColor == null) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        if (shouldChooseColor) carInfo = await loadDriverCarInfo();
      }
      final carBrand = carInfo.brand;
      final carModel = carInfo.model;
      final carColor = carInfo.color.trim();
      final carPlate = carInfo.plate;
      if (kDebugMode) {
        // TEMP DEBUG
        debugPrint('[CreateOrderScreen] car_color=$carColor');
      }
      // 1) Publish the announcement to the server FIRST and capture the REAL
      //    server id (UUID). Storing that same id locally is what makes the
      //    delete button able to remove the row on the server too (and
      //    broadcast `trip_deleted` to every passenger device).
      final serverResponse = await ApiService.createTrip({
        'driver_id': widget.driverPhone,
        'driver_name': widget.driverName,
        'driver_phone': widget.driverPhone,
        'from_location': _pickupController.text.trim(),
        'to_location': _destinationController.text.trim(),
        'departure_time': _departureTime!.toIso8601String(),
        'duration_minutes': durationTotalMinutes,
        'car_brand': carBrand,
        'car_model': carModel,
        'car_color': carColor,
        'car_plate': carPlate,
        'price':
            int.tryParse(
              _priceController.text.trim().replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0,
        'available_seats': _seats,
      }, returnEnvelope: true);
      if (serverResponse == null) {
        throw Exception(
          'Эълон нашр нашуд. Интернетро санҷед ва бо Google ворид шавед.',
        );
      }
      final serverTrip = serverResponse['trip'] as Map<String, dynamic>? ?? {};
      final tripId = serverTrip['id']?.toString() ?? '';
      if (tripId.isNotEmpty) {
        await _uploadTripPhotosInBackground(carInfo.photoPaths, tripId);
      }

      // 2) Build the local order using the server id when available
      //    (offline fallback keeps a local timestamp id).
      final order = models.Order(
        id: tripId.isNotEmpty
            ? tripId
            : DateTime.now().millisecondsSinceEpoch.toString(),
        fromLocation: _pickupController.text,
        toLocation: _destinationController.text,
        price: _priceController.text,
        duration: _formatDuration(durationTotalMinutes),
        durationMinutes: durationTotalMinutes,
        seats: _seats,
        notes: _notesController.text,
        createdAt: DateTime.now().toIso8601String(),
        departureTime: _departureTime!.toIso8601String(),
        driverName: widget.driverName,
        driverPhone: widget.driverPhone,
        carBrand: carBrand,
        carModel: carModel,
        carColor: carColor,
        carPlate: carPlate,
      );

      // 3) Persist the order locally (SharedPreferences) so it appears in
      //    "Эълонҳои ман" and survives app restarts.
      await models.saveOrder(order);

      if (!mounted) return;
      _publishAnimationController.stop();
      setState(() => _isLoading = false);

      // Show success dialog
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  AppIcons.check_rounded,
                  size: 36,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Эълон бо муваффақият гузошта шуд',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Мусофирон метавонанд ин сафарро интихоб кунанд',
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context); // Close dialog
                Navigator.pop(context); // Go back to home
              },
              child: const Text(
                'OK',
                style: TextStyle(
                  color: Color(0xFF0066FF),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _publishAnimationController.stop();
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ҳангоми гузоштани эълон хато шуд: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<bool?> _showMissingCarColorDialog() async {
    const colors = [
      '\u0421\u0430\u0444\u0435\u0434', '\u0421\u0438\u0451\u04b3', '\u041d\u0443\u049b\u0440\u0430\u0433\u04e3', '\u041c\u0435\u0442\u0430\u043b\u043b\u0438\u043a',
      '\u041a\u0430\u0431\u0443\u0434', '\u0417\u0430\u0440\u0434', '\u0421\u0430\u0431\u0437', '\u0421\u0443\u0440\u0445',
    ];
    String? selectedColor;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          content: const Text('\u0420\u0430\u043d\u0433\u0438 \u043c\u043e\u0448\u0438\u043d \u04b3\u0430\u043d\u04ef\u0437 \u0438\u043d\u0442\u0438\u0445\u043e\u0431 \u043d\u0430\u0448\u0443\u0434\u0430\u0430\u0441\u0442'),
          actions: [
            TextButton(
              onPressed: selectedColor == null
                  ? null
                  : () async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('driver_car_color', selectedColor!);
                      if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                    },
              child: const Text('\u0418\u043d\u0442\u0438\u0445\u043e\u0431 \u043a\u0430\u0440\u0434\u0430\u043d'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('\u0411\u0435 \u0440\u0430\u043d\u0433 \u0438\u0434\u043e\u043c\u0430 \u0434\u043e\u0434\u0430\u043d'),
            ),
            DropdownButton<String>(
              value: selectedColor,
              hint: const Text('Ранг'),
              items: colors.map((color) => DropdownMenuItem(value: color, child: Text(color))).toList(),
              onChanged: (color) => setDialogState(() => selectedColor = color),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadTripPhotosInBackground(
    List<String> paths,
    String tripId,
  ) async {
    try {
      if (paths.any((path) => path.isEmpty)) {
        if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload skipped: no photo paths');
        return;
      }
      final originals = paths.map(File.new).toList();
      final originalsExist =
          await Future.wait(originals.map((file) => file.exists()));
      if (kDebugMode) {
        debugPrint('[CreateOrderScreen] trip $tripId photo files present: '
            '${originalsExist.where((exists) => exists).length}/3');
      }
      if (!originalsExist.every((exists) => exists)) {
        if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload skipped: files missing');
        return;
      }
      if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload started: ${originals.length} files');

      final temporaryDirectory = await getTemporaryDirectory();
      const labels = ['front', 'rear', 'side'];
      final uploadFiles = <File>[];
      for (var index = 0; index < originals.length; index++) {
        final targetPath =
            '${temporaryDirectory.path}${Platform.pathSeparator}'
            '${labels[index]}.webp';
        var uploadFile = originals[index];
        try {
          final compressed = await FlutterImageCompress.compressAndGetFile(
            originals[index].path,
            targetPath,
            minWidth: 1280,
            minHeight: 1280,
            quality: 80,
            keepExif: false,
            format: CompressFormat.webp,
          );
          if (compressed != null) {
            final compressedFile = File(compressed.path);
            if (await compressedFile.exists() &&
                await compressedFile.length() > 0) {
              uploadFile = compressedFile;
            }
          }
        } catch (_) {
          uploadFile = originals[index];
        }
        uploadFiles.add(uploadFile);
      }
      final uploadedTrip = await ApiService.uploadTripPhotos(
        tripId,
        uploadFiles[0],
        uploadFiles[1],
        uploadFiles[2],
      );
      if (uploadedTrip == null) {
        throw StateError('Боргузории акси сафар иҷро нашуд');
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[CreateOrderScreen] photo upload failed for trip $tripId: $error');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Боркунии аксҳо муваффақ нашуд')),
      );
    }
  }

  String _formatDuration(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '$minutes дақиқа';
    if (minutes == 0) return '$hours соат';
    return '$hours соат $minutes дақиқа';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FF),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/background_announce.png',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFF4F8FF), Color(0xFFFFFFFF)],
                  ),
                ),
              ),
            ),
          ),
          const Positioned.fill(child: SnowLayer()),
          SafeArea(
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  _buildPremiumHeader(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 20, bottom: 16),
                      child: Column(
                        children: [
                          _buildLocationField(
                            controller: _pickupController,
                            hintText: '\u0410\u0437 \u043A\u0443\u04B7\u043E \u043C\u0435\u0440\u0430\u0432\u0435\u0434?',
                            icon: Icons.near_me_rounded,
                            locations: _locations,
                          ),
                          const SizedBox(height: 12),
                          _buildLocationField(
                            controller: _destinationController,
                            hintText: '\u0411\u0430 \u043A\u0443\u04B7\u043E \u0440\u0430\u0444\u0442\u0430\u043D \u043C\u0435\u0445\u043E\u04B3\u0435\u0434?',
                            icon: Icons.location_on_rounded,
                            locations: _locations,
                          ),
                          const SizedBox(height: 12),
                          _buildPriceField(),
                          const SizedBox(height: 12),
                          _buildDepartureField(),
                          const SizedBox(height: 24),
                          _buildSeatsField(),
                          const SizedBox(height: 16),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _buildNotesCard(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: _buildPublishButton(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SizedBox(
        height: 76,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  '\u042D\u044A\u043B\u043E\u043D \u043A\u0430\u0440\u0434\u0430\u043D',
                  style: TextStyle(
                    color: Color(0xFF14214D),
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 56,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Color(0xFF1F6BFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 5,
                  shadowColor: const Color(0x33142B63),
                  child: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    color: const Color(0xFF14214D),
                    iconSize: 21,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteCard() {
    return _buildCard(
      title: 'Масири сафар',
      icon: AppIcons.route_rounded,
      child: Column(
        children: [
          _buildLocationField(
            controller: _pickupController,
            hintText: 'Аз куҷо меравед?',
            icon: AppIcons.trip_origin_rounded,
            locations: _locations,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                children: List.generate(
                  3,
                  (_) => Container(
                    width: 2,
                    height: 5,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    color: const Color(0xFFB9CFFF),
                  ),
                ),
              ),
            ),
          ),
          _buildLocationField(
            controller: _destinationController,
            hintText: 'Ба куҷо меравед?',
            icon: AppIcons.location_on_rounded,
            locations: _locations,
          ),
        ],
      ),
    );
  }

  Widget _buildTripOptionsCard() {
    return _buildCard(
      title: 'Шартҳои сафар',
      icon: AppIcons.tune_rounded,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildPriceField()),
              const SizedBox(width: 12),
              Expanded(child: _buildSeatsField()),
            ],
          ),
          const SizedBox(height: 14),
          _buildDepartureField(),
        ],
      ),
    );
  }

  Widget _buildNotesCard() {
    return _buildCard(
      title: 'Эзоҳ',
      icon: AppIcons.notes_rounded,
      child: TextFormField(
        controller: _notesController,
        maxLines: 3,
        decoration: _inputDecoration('Маълумоти иловагӣ...'),
      ),
    );
  }

  Widget _buildCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5ECF8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF2FF),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: const Color(0xFF0066FF), size: 19),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: const Color(0xFFF8FAFF),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE0E8F5)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE0E8F5)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFF0066FF), width: 1.5),
    ),
  );

  Widget _buildPriceField() => _fieldCard(
    icon: Icons.account_balance_wallet_rounded,
    content: TextFormField(
      controller: _priceController,
      keyboardType: TextInputType.number,
      style: const TextStyle(fontSize: 17, color: Color(0xFF2B3A67)),
      decoration: const InputDecoration(
        hintText: '\u041D\u0430\u0440\u0445 (\u0441\u043E\u043C\u043E\u043D\u04E3)',
        border: InputBorder.none,
        isCollapsed: true,
      ),
    ),
  );

  Widget _buildSeatsField() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFE8EEFB),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.groups_rounded, color: Color(0xFF1F6BFF), size: 28),
              SizedBox(width: 12),
              Text(
                '\u04B6\u043E\u0439\u04B3\u043E\u0438 \u0445\u043E\u043B\u04E3:',
                style: TextStyle(
                  color: Color(0xFF14214D),
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _seatButton(
                onTap: _seats > 1 ? () => setState(() => _seats--) : null,
                icon: Icons.remove_rounded,
                filled: false,
              ),
              SizedBox(
                width: 104,
                child: Center(
                  child: Text(
                    '$_seats',
                    /*
import 'package:intertaxi/app_icons.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/intertaxi_models.dart' as models;
import '../services/api_service.dart';
import '../services/driver_car_info.dart';
import '../widgets/city_selection_modal.dart';
import '../data/tajik_location_coordinates.dart';
import '../utils/route_metrics.dart';

/// InterTaxi Create Order Screen
/// Allows drivers to create new ride orders
class CreateOrderScreen extends StatefulWidget {
  final String driverName;
  final String driverPhone;

  const CreateOrderScreen({
    super.key,
    required this.driverName,
    required this.driverPhone,
  });

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _pickupController = TextEditingController();
  final _destinationController = TextEditingController();
  final _priceController = TextEditingController();
  final _notesController = TextEditingController();

  int _seats = 3;
  DateTime? _departureTime;
  bool _isLoading = false;
  bool _routeDurationApproximate = false;
  late final AnimationController _publishAnimationController;

  final List<String> _locations = tajikCities;

  @override
  void dispose() {
    _publishAnimationController.dispose();
    _pickupController.dispose();
    _destinationController.dispose();
    _priceController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _publishAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  Future<int> _calculateDurationMinutes() async {
    final from = locationCoordinatesFor(_pickupController.text);
    final to = locationCoordinatesFor(_destinationController.text);
    if (from == null || to == null) return 0;

    try {
      final uri = Uri.https(
        'router.project-osrm.org',
        '/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        {'overview': 'false'},
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final metrics = RouteMetrics.fromOsrm(
          data,
          straightLineMeters: const Distance().as(
            LengthUnit.Kilometer, from, to,
          ) * 1000,
        );
        _routeDurationApproximate = false;
        return (metrics.durationSeconds / 60).round();
      }
    } catch (_) {
      // Use a conservative local estimate if routing is temporarily offline.
    }

    final estimate = RouteMetrics.estimate(
      const Distance().as(LengthUnit.Kilometer, from, to) * 1000,
    );
    _routeDurationApproximate = true;
    return (estimate.durationSeconds / 60).round().clamp(1, 24 * 60).toInt();
  }

  Future<void> _selectDepartureTime() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime.now().add(const Duration(days: 1)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF0066FF),
              onPrimary: Colors.white,
              surface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      final TimeOfDay? time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
        builder: (context, child) {
          return Theme(
            data: Theme.of(context).copyWith(
              colorScheme: const ColorScheme.light(
                primary: Color(0xFF0066FF),
                onPrimary: Colors.white,
                surface: Colors.white,
              ),
            ),
            child: child!,
          );
        },
      );

      if (time != null) {
        setState(() {
          _departureTime = DateTime(
            picked.year,
            picked.month,
            picked.day,
            time.hour,
            time.minute,
          );
        });
      }
    }
  }

  Future<void> _handleCreateOrder() async {
    if (_pickupController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан макони оғозро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_destinationController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан макони таъинотро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_priceController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан нархро ворид кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_departureTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Лутфан вақти рафтанро интихоб кунед'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    _publishAnimationController.repeat();

    try {
      final prefs = await SharedPreferences.getInstance();
      final durationTotalMinutes = await _calculateDurationMinutes();
      if (durationTotalMinutes <= 0) {
        throw Exception('Давомнокии масир муайян карда нашуд');
      }
      if (_routeDurationApproximate && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            'Тақрибан: ${_formatDuration(durationTotalMinutes)} (масир дастрас нест)',
          )),
        );
      }
      var carInfo = await loadDriverCarInfo();
      if (carInfo.color.trim().isEmpty) {
        final shouldChooseColor = await _showMissingCarColorDialog();
        if (shouldChooseColor == null) {
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        if (shouldChooseColor) carInfo = await loadDriverCarInfo();
      }
      final carBrand = carInfo.brand;
      final carModel = carInfo.model;
      final carColor = carInfo.color.trim();
      final carPlate = carInfo.plate;
      if (kDebugMode) {
        // TEMP DEBUG
        debugPrint('[CreateOrderScreen] car_color=$carColor');
      }
      // 1) Publish the announcement to the server FIRST and capture the REAL
      //    server id (UUID). Storing that same id locally is what makes the
      //    delete button able to remove the row on the server too (and
      //    broadcast `trip_deleted` to every passenger device).
      final serverResponse = await ApiService.createTrip({
        'driver_id': widget.driverPhone,
        'driver_name': widget.driverName,
        'driver_phone': widget.driverPhone,
        'from_location': _pickupController.text.trim(),
        'to_location': _destinationController.text.trim(),
        'departure_time': _departureTime!.toIso8601String(),
        'duration_minutes': durationTotalMinutes,
        'car_brand': carBrand,
        'car_model': carModel,
        'car_color': carColor,
        'car_plate': carPlate,
        'price':
            int.tryParse(
              _priceController.text.trim().replaceAll(RegExp(r'[^0-9]'), ''),
            ) ??
            0,
        'available_seats': _seats,
      }, returnEnvelope: true);
      if (serverResponse == null) {
        throw Exception(
          'Эълон нашр нашуд. Интернетро санҷед ва бо Google ворид шавед.',
        );
      }
      final serverTrip = serverResponse['trip'] as Map<String, dynamic>? ?? {};
      final tripId = serverTrip['id']?.toString() ?? '';
      if (tripId.isNotEmpty) {
        await _uploadTripPhotosInBackground(carInfo.photoPaths, tripId);
      }

      // 2) Build the local order using the server id when available
      //    (offline fallback keeps a local timestamp id).
      final order = models.Order(
        id: tripId.isNotEmpty
            ? tripId
            : DateTime.now().millisecondsSinceEpoch.toString(),
        fromLocation: _pickupController.text,
        toLocation: _destinationController.text,
        price: _priceController.text,
        duration: _formatDuration(durationTotalMinutes),
        durationMinutes: durationTotalMinutes,
        seats: _seats,
        notes: _notesController.text,
        createdAt: DateTime.now().toIso8601String(),
        departureTime: _departureTime!.toIso8601String(),
        driverName: widget.driverName,
        driverPhone: widget.driverPhone,
        carBrand: carBrand,
        carModel: carModel,
        carColor: carColor,
        carPlate: carPlate,
      );

      // 3) Persist the order locally (SharedPreferences) so it appears in
      //    "Эълонҳои ман" and survives app restarts.
      await models.saveOrder(order);

      if (!mounted) return;
      _publishAnimationController.stop();
      setState(() => _isLoading = false);

      // Show success dialog
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: const BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  AppIcons.check_rounded,
                  size: 36,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Эълон бо муваффақият гузошта шуд',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Мусофирон метавонанд ин сафарро интихоб кунанд',
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context); // Close dialog
                Navigator.pop(context); // Go back to home
              },
              child: const Text(
                'OK',
                style: TextStyle(
                  color: Color(0xFF0066FF),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _publishAnimationController.stop();
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ҳангоми гузоштани эълон хато шуд: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<bool?> _showMissingCarColorDialog() async {
    const colors = [
      '\u0421\u0430\u0444\u0435\u0434', '\u0421\u0438\u0451\u04b3', '\u041d\u0443\u049b\u0440\u0430\u0433\u04e3', '\u041c\u0435\u0442\u0430\u043b\u043b\u0438\u043a',
      '\u041a\u0430\u0431\u0443\u0434', '\u0417\u0430\u0440\u0434', '\u0421\u0430\u0431\u0437', '\u0421\u0443\u0440\u0445',
    ];
    String? selectedColor;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          content: const Text('\u0420\u0430\u043d\u0433\u0438 \u043c\u043e\u0448\u0438\u043d \u04b3\u0430\u043d\u04ef\u0437 \u0438\u043d\u0442\u0438\u0445\u043e\u0431 \u043d\u0430\u0448\u0443\u0434\u0430\u0430\u0441\u0442'),
          actions: [
            TextButton(
              onPressed: selectedColor == null
                  ? null
                  : () async {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setString('driver_car_color', selectedColor!);
                      if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                    },
              child: const Text('\u0418\u043d\u0442\u0438\u0445\u043e\u0431 \u043a\u0430\u0440\u0434\u0430\u043d'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('\u0411\u0435 \u0440\u0430\u043d\u0433 \u0438\u0434\u043e\u043c\u0430 \u0434\u043e\u0434\u0430\u043d'),
            ),
            DropdownButton<String>(
              value: selectedColor,
              hint: const Text('Ранг'),
              items: colors.map((color) => DropdownMenuItem(value: color, child: Text(color))).toList(),
              onChanged: (color) => setDialogState(() => selectedColor = color),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadTripPhotosInBackground(
    List<String> paths,
    String tripId,
  ) async {
    try {
      if (paths.any((path) => path.isEmpty)) {
        if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload skipped: no photo paths');
        return;
      }
      final originals = paths.map(File.new).toList();
      final originalsExist =
          await Future.wait(originals.map((file) => file.exists()));
      if (kDebugMode) {
        debugPrint('[CreateOrderScreen] trip $tripId photo files present: '
            '${originalsExist.where((exists) => exists).length}/3');
      }
      if (!originalsExist.every((exists) => exists)) {
        if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload skipped: files missing');
        return;
      }
      if (kDebugMode) debugPrint('[CreateOrderScreen] photo upload started: ${originals.length} files');

      final temporaryDirectory = await getTemporaryDirectory();
      const labels = ['front', 'rear', 'side'];
      final uploadFiles = <File>[];
      for (var index = 0; index < originals.length; index++) {
        final targetPath =
            '${temporaryDirectory.path}${Platform.pathSeparator}'
            '${labels[index]}.webp';
        var uploadFile = originals[index];
        try {
          final compressed = await FlutterImageCompress.compressAndGetFile(
            originals[index].path,
            targetPath,
            minWidth: 1280,
            minHeight: 1280,
            quality: 80,
            keepExif: false,
            format: CompressFormat.webp,
          );
          if (compressed != null) {
            final compressedFile = File(compressed.path);
            if (await compressedFile.exists() &&
                await compressedFile.length() > 0) {
              uploadFile = compressedFile;
            }
          }
        } catch (_) {
          uploadFile = originals[index];
        }
        uploadFiles.add(uploadFile);
      }
      final uploadedTrip = await ApiService.uploadTripPhotos(
        tripId,
        uploadFiles[0],
        uploadFiles[1],
        uploadFiles[2],
      );
      if (uploadedTrip == null) {
        throw StateError('Боргузории акси сафар иҷро нашуд');
      }
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[CreateOrderScreen] photo upload failed for trip $tripId: $error');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Боркунии аксҳо муваффақ нашуд')),
      );
    }
  }

  String _formatDuration(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return '$minutes дақиқа';
    if (minutes == 0) return '$hours соат';
    return '$hours соат $minutes дақиқа';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FF),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/images/background_announce.png',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFF4F8FF), Color(0xFFFFFFFF)],
                  ),
                ),
              ),
            ),
          ),
          const Positioned.fill(child: SnowLayer()),
          SafeArea(
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  _buildPremiumHeader(),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 20, bottom: 16),
                      child: Column(
                        children: [
                          _buildLocationField(
                            controller: _pickupController,
                            hintText: '\u0410\u0437 \u043A\u0443\u04B7\u043E \u043C\u0435\u0440\u0430\u0432\u0435\u0434?',
                            icon: Icons.near_me_rounded,
                            locations: _locations,
                          ),
                          const SizedBox(height: 12),
                          _buildLocationField(
                            controller: _destinationController,
                            hintText: '\u0411\u0430 \u043A\u0443\u04B7\u043E \u0440\u0430\u0444\u0442\u0430\u043D \u043C\u0435\u0445\u043E\u04B3\u0435\u0434?',
                            icon: Icons.location_on_rounded,
                            locations: _locations,
                          ),
                          const SizedBox(height: 12),
                          _buildPriceField(),
                          const SizedBox(height: 12),
                          _buildDepartureField(),
                          const SizedBox(height: 24),
                          _buildSeatsField(),
                          const SizedBox(height: 16),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _buildNotesCard(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: _buildPublishButton(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SizedBox(
        height: 76,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  '\u042D\u044A\u043B\u043E\u043D \u043A\u0430\u0440\u0434\u0430\u043D',
                  style: TextStyle(
                    color: Color(0xFF14214D),
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 56,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Color(0xFF1F6BFF),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 5,
                  shadowColor: const Color(0x33142B63),
                  child: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    color: const Color(0xFF14214D),
                    iconSize: 21,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteCard() {
    return _buildCard(
      title: 'Масири сафар',
      icon: AppIcons.route_rounded,
      child: Column(
        children: [
          _buildLocationField(
            controller: _pickupController,
            hintText: 'Аз куҷо меравед?',
            icon: AppIcons.trip_origin_rounded,
            locations: _locations,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                children: List.generate(
                  3,
                  (_) => Container(
                    width: 2,
                    height: 5,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    color: const Color(0xFFB9CFFF),
                  ),
                ),
              ),
            ),
          ),
          _buildLocationField(
            controller: _destinationController,
            hintText: 'Ба куҷо меравед?',
            icon: AppIcons.location_on_rounded,
            locations: _locations,
          ),
        ],
      ),
    );
  }

  Widget _buildTripOptionsCard() {
    return _buildCard(
      title: 'Шартҳои сафар',
      icon: AppIcons.tune_rounded,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _buildPriceField()),
              const SizedBox(width: 12),
              Expanded(child: _buildSeatsField()),
            ],
          ),
          const SizedBox(height: 14),
          _buildDepartureField(),
        ],
      ),
    );
  }

  Widget _buildNotesCard() {
    return _buildCard(
      title: 'Эзоҳ',
      icon: AppIcons.notes_rounded,
      child: TextFormField(
        controller: _notesController,
        maxLines: 3,
        decoration: _inputDecoration('Маълумоти иловагӣ...'),
      ),
    );
  }

  Widget _buildCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE5ECF8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF2FF),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: const Color(0xFF0066FF), size: 19),
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: const Color(0xFFF8FAFF),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE0E8F5)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFE0E8F5)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFF0066FF), width: 1.5),
    ),
  );

  Widget _buildPriceField() => TextFormField(
    controller: _priceController,
    keyboardType: TextInputType.number,
    decoration: _inputDecoration('Нарх (сомонӣ)').copyWith(
      prefixIcon: const Icon(AppIcons.payments_rounded, color: Color(0xFF0066FF)),
    ),
  );

  Widget _buildSeatsField() {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE0E8F5)),
      ),
      child: Row(
        children: [
          const Icon(
            AppIcons.event_seat_rounded,
            color: Color(0xFF0066FF),
            size: 20,
          ),
          const Spacer(),
          IconButton(
            onPressed: _seats > 1 ? () => setState(() => _seats--) : null,
            icon: const Icon(AppIcons.remove_circle_outline_rounded),
            color: const Color(0xFF0066FF),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '$_seats',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          IconButton(
            onPressed: _seats < 8 ? () => setState(() => _seats++) : null,
            icon: const Icon(AppIcons.add_circle_outline_rounded),
            color: const Color(0xFF0066FF),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
          ),
        ],
      ),
    );
  }

  Widget _buildDepartureField() {
    return InkWell(
      onTap: _selectDepartureTime,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE0E8F5)),
        ),
        child: Row(
          children: [
            const Icon(AppIcons.schedule_rounded, color: Color(0xFF0066FF)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _departureTime == null
                    ? 'Вақти рафтанро интихоб кунед'
                    : '${_departureTime!.hour.toString().padLeft(2, '0')}:${_departureTime!.minute.toString().padLeft(2, '0')}  ${_departureTime!.day.toString().padLeft(2, '0')}.${_departureTime!.month.toString().padLeft(2, '0')}.${_departureTime!.year}',
                style: TextStyle(
                  color: _departureTime == null
                      ? Colors.grey[600]
                      : Colors.black87,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(AppIcons.chevron_right_rounded, color: Color(0xFF7B8AA6)),
          ],
        ),
      ),
    );
  }

  Widget _buildPublishButton() {
    return SizedBox(
      width: double.infinity,
      height: 60,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          onTap: _isLoading ? null : _handleCreateOrder,
          borderRadius: BorderRadius.circular(30),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              gradient: const LinearGradient(
                colors: [Color(0xFF1F6BFF), Color(0xFF0A5CFF)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1F6BFF).withValues(alpha: 0.28),
                  blurRadius: 20,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isLoading)
                  AnimatedBuilder(
                    animation: _publishAnimationController,
                    builder: (context, child) => Transform.rotate(
                      angle: _publishAnimationController.value * 6.28318,
                      child: child,
                    ),
                    child: const Icon(Icons.campaign_rounded, color: Colors.white, size: 24),
                  )
                else
                  const Icon(Icons.campaign_rounded, color: Colors.white, size: 24),
                const SizedBox(width: 12),
                const Text(
                  '\u042D\u044A\u043B\u043E\u043D \u043A\u0430\u0440\u0434\u0430\u043D',
                  style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationField({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    required List<String> locations,
  }) {
    return _fieldCard(
      icon: icon,
      content: Text(
        controller.text.isEmpty ? hintText : controller.text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 17,
          color: controller.text.isEmpty
              ? const Color(0xFF2B3A67)
              : const Color(0xFF2B3A67),
          fontWeight: FontWeight.w500,
        ),
      ),
      onTap: () async {
        final selected = await showCitySelectionSheet(
          context: context,
          title: hintText,
          cities: locations,
          selectedCity: controller.text.isEmpty ? null : controller.text,
        );
        if (selected != null && mounted) {
          setState(() => controller.text = selected);
        }
      },
    );
  }
}
*/

                    style: const TextStyle(
                      color: Color(0xFF14214D),
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              _seatButton(
                onTap: _seats < 8 ? () => setState(() => _seats++) : null,
                icon: Icons.add_rounded,
                filled: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _seatButton({
    required VoidCallback? onTap,
    required IconData icon,
    required bool filled,
  }) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: filled ? null : Colors.white,
        gradient: filled
            ? const LinearGradient(
                colors: [Color(0xFF1F6BFF), Color(0xFF0A5CFF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        boxShadow: [
          BoxShadow(
            color: dkShadow(Color(0xFF1F6BFF).withValues(alpha: filled ? 0.28 : 0.12)),
            blurRadius: filled ? 18 : 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, color: filled ? Colors.white : const Color(0xFF1F6BFF)),
        iconSize: 28,
      ),
    );
  }

  Widget _buildDepartureField() {
    final label = _departureTime == null
        ? '\u0420\u04EF\u0437 \u0432\u0430 \u0432\u0430\u049B\u0442'
        : '${_departureTime!.hour.toString().padLeft(2, '0')}:${_departureTime!.minute.toString().padLeft(2, '0')}  ${_departureTime!.day.toString().padLeft(2, '0')}.${_departureTime!.month.toString().padLeft(2, '0')}.${_departureTime!.year}';
    return _fieldCard(
      icon: Icons.calendar_month_rounded,
      content: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
        style: const TextStyle(fontSize: 17, color: Color(0xFF2B3A67)),
      ),
      onTap: _selectDepartureTime,
    );
  }

  Widget _fieldCard({
    required IconData icon,
    required Widget content,
    VoidCallback? onTap,
  }) {
    return Container(
      height: 72,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: dkShadow(Color(0xFF496BA8).withValues(alpha: 0.12)),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(32),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE8F0FF),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 26, color: const Color(0xFF1F6BFF)),
                ),
                const SizedBox(width: 14),
                Expanded(child: content),
                const Icon(Icons.chevron_right_rounded, size: 28, color: Color(0xFF14214D)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPublishButton() {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        onPressed: _isLoading ? null : _handleCreateOrder,
        icon: _isLoading
            ? AnimatedBuilder(
                animation: _publishAnimationController,
                builder: (context, child) => Transform.rotate(
                  angle: _publishAnimationController.value * 6.28318,
                  child: child,
                ),
                child: const Icon(AppIcons.directions_car_rounded, size: 22),
              )
            : const Icon(AppIcons.directions_car_rounded),
        label: const Text(
          'Эълон кардан',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1769E0),
          disabledBackgroundColor: const Color(0xFF9CC2FF),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationField({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    required List<String> locations,
  }) {
    return InkWell(
      onTap: () async {
        final selected = await showCitySelectionSheet(
          context: context,
          title: hintText,
          cities: locations,
          selectedCity: controller.text.isEmpty ? null : controller.text,
        );
        if (selected != null && mounted) {
          setState(() => controller.text = selected);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.grey[300]!, width: 1),
        ),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF0066FF), size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                controller.text.isEmpty ? hintText : controller.text,
                style: TextStyle(
                  fontSize: 15,
                  color: controller.text.isEmpty
                      ? Colors.grey[600]
                      : Colors.black87,
                  fontWeight: controller.text.isEmpty
                      ? FontWeight.normal
                      : FontWeight.w500,
                ),
              ),
            ),
            Icon(
              AppIcons.arrow_forward_ios_rounded,
              size: 16,
              color: Colors.grey[600],
            ),
          ],
        ),
      ),
    );
  }
}
