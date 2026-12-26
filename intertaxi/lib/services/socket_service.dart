import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'api_service.dart';

/// Singleton service managing the Socket.IO connection to the Flask-SocketIO backend.
///
/// Handles connection lifecycle and provides typed event streams for:
/// - Driver trip posting (`post_trip` / `new_trip`)
/// - Passenger trip search (`get_trips` / `trips_list`)
/// - Passenger trip booking (`book_trip` / `booking_confirmed` / `trip_updated`)
class SocketService {
  SocketService._();

  static final SocketService instance = SocketService._();

  io.Socket? _socket;
  bool _isConnected = false;
  Timer? _connectTimeout;
  Timer? _reconnectTimer;
  String? _lastUrl;
  String? _lastUserId;
  String? _lastRole;
  bool _manualDisconnect = false;
  int _reconnectDelaySeconds = 2;

  // Controllers for broadcasting events to listeners
  final _newOrderController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _orderAcceptedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _locationUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _connectionStatusController = StreamController<bool>.broadcast();

  // Trip-specific controllers
  final _newTripController = StreamController<Map<String, dynamic>>.broadcast();
  final _tripsListController =
      StreamController<List<Map<String, dynamic>>>.broadcast();
  final _bookingConfirmedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _tripUpdatedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _passengerBookedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _bookingDecisionController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _bookingMessageController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _tripDeletedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _tripCompletedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _reviewCreatedController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  /// Stream of new orders broadcast from the server (for drivers).
  Stream<Map<String, dynamic>> get onNewOrder => _newOrderController.stream;

  /// Stream of order accepted events (for passengers).
  Stream<Map<String, dynamic>> get onOrderAccepted =>
      _orderAcceptedController.stream;

  /// Stream of driver GPS location updates (for passengers tracking a driver).
  Stream<Map<String, dynamic>> get onLocationUpdate =>
      _locationUpdateController.stream;

  /// Stream of connection status changes (true = connected, false = disconnected).
  Stream<bool> get onConnectionStatus => _connectionStatusController.stream;

  /// Stream of newly posted trips (broadcast when any driver posts a trip).
  Stream<Map<String, dynamic>> get onNewTrip => _newTripController.stream;

  /// Stream of trips list received from the server (response to get_trips or on connect).
  Stream<List<Map<String, dynamic>>> get onTripsList =>
      _tripsListController.stream;

  /// Stream of booking confirmation events (for the passenger who booked).
  Stream<Map<String, dynamic>> get onBookingConfirmed =>
      _bookingConfirmedController.stream;

  /// Stream of trip update events (broadcast when a trip is booked / status changes).
  Stream<Map<String, dynamic>> get onTripUpdated =>
      _tripUpdatedController.stream;

  /// Stream of passenger booking notifications for drivers.
  Stream<Map<String, dynamic>> get onPassengerBooked =>
      _passengerBookedController.stream;

  Stream<Map<String, dynamic>> get onBookingDecision =>
      _bookingDecisionController.stream;
  Stream<Map<String, dynamic>> get onBookingMessage =>
      _bookingMessageController.stream;

  /// Stream of trip deletion events — `{"id": <trip_id>}` — broadcast when any
  /// driver (or the server) removes a trip. Passengers and drivers should
  /// remove the matching trip from their lists instantly.
  Stream<Map<String, dynamic>> get onTripDeleted =>
      _tripDeletedController.stream;

  Stream<Map<String, dynamic>> get onTripCompleted =>
      _tripCompletedController.stream;

  Stream<Map<String, dynamic>> get onReviewCreated =>
      _reviewCreatedController.stream;

  /// Stream of error messages from the server.
  Stream<String> get onError => _errorController.stream;

  /// Whether the socket is currently connected.
  bool get isConnected => _isConnected;

  /// The underlying socket ID (null when disconnected).
  String? get socketId => _socket?.id;

  /// Connects to the Flask-SocketIO server.
  ///
  /// [url] is optional — when omitted, the effective backend address from
  /// [ApiService.resolveBaseUrl] is used (custom override if the user set
  /// one in Profile в†’ Сервер, otherwise the platform default).
  /// [userId] and [role] are sent as query parameters so the server can
  /// identify and route messages to this client.
  Future<void> connect({
    String? url,
    required String userId,
    required String role,
  }) async {
    _manualDisconnect = false;
    // Avoid creating a duplicate connection.
    if (_socket != null && _isConnected) {
      debugPrint('[SocketService] Already connected.');
      return;
    }

    url ??= await ApiService.resolveBaseUrl();
    final token = await ApiService.firebaseIdToken();
    if (token == null || token.isEmpty) {
      debugPrint('[SocketService] Firebase token unavailable; socket not connected.');
      return;
    }
    _lastUrl = url;
    _lastUserId = userId;
    _lastRole = role;
    _connectTimeout?.cancel();
    _connectTimeout = null;

    _socket = io.io(
      url,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableForceNew()
          .disableReconnection()
          .setAuth({'token': token})
          .setQuery({'user_id': userId, 'role': role})
          .build(),
    );

    _registerEventHandlers();
    // Register handlers before connecting so a fast handshake cannot race
    // past `onConnect` and leave the service stuck in a false disconnected state.
    _socket!.connect();

    // Give up on this connection attempt after 30 s so the UI is never left
    // waiting forever on a cold-starting / unreachable server.
    _connectTimeout = Timer(const Duration(seconds: 30), () {
      if (!_isConnected) {
        debugPrint('[SocketService] Connect timeout after 30s — resetting');
        _socket?.disconnect();
        _socket?.dispose();
        _socket = null;
        _connectionStatusController.add(false);
        _scheduleReconnect();
      }
    });
  }

  void _registerEventHandlers() {
    final socket = _socket!;

    socket.onConnect((_) {
      _isConnected = true;
      _reconnectDelaySeconds = 2;
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _connectTimeout?.cancel();
      _connectTimeout = null;
      _connectionStatusController.add(true);
      debugPrint('[SocketService] Connected — id: ${socket.id}');
    });

    socket.onDisconnect((_) {
      _isConnected = false;
      _connectionStatusController.add(false);
      debugPrint('[SocketService] Disconnected');
      _scheduleReconnect();
    });
    socket.on('connect_error', (_) => _scheduleReconnect());

    socket.onConnectError((error) {
      _isConnected = false;
      _connectionStatusController.add(false);
      debugPrint('[SocketService] Connection error: $error');
      _scheduleReconnect();
    });

    socket.onError((error) {
      debugPrint('[SocketService] Socket error: $error');
    });

    // --- Application events ---

    // New order broadcast (driver receives this)
    socket.on('new_order', (data) {
      debugPrint('[SocketService] new_order received: $data');
      if (data is Map<String, dynamic>) {
        _newOrderController.add(data);
      } else if (data is String) {
        try {
          _newOrderController.add(jsonDecode(data) as Map<String, dynamic>);
        } catch (_) {
          debugPrint('[SocketService] Failed to parse new_order data');
        }
      }
    });

    // Order accepted broadcast (passenger receives this)
    socket.on('accept_order', (data) {
      debugPrint('[SocketService] accept_order received: $data');
      if (data is Map<String, dynamic>) {
        _orderAcceptedController.add(data);
      } else if (data is String) {
        try {
          _orderAcceptedController.add(
            jsonDecode(data) as Map<String, dynamic>,
          );
        } catch (_) {
          debugPrint('[SocketService] Failed to parse accept_order data');
        }
      }
    });

    // Driver location update (passenger receives this)
    socket.on('update_location', (data) {
      debugPrint('[SocketService] update_location received: $data');
      if (data is Map<String, dynamic>) {
        _locationUpdateController.add(data);
      } else if (data is String) {
        try {
          _locationUpdateController.add(
            jsonDecode(data) as Map<String, dynamic>,
          );
        } catch (_) {
          debugPrint('[SocketService] Failed to parse update_location data');
        }
      }
    });

    // Generic server message (optional logging)
    socket.on('message', (data) {
      debugPrint('[SocketService] message: $data');
    });

    // --- Trip events (new architecture) ---

    // New trip posted by any driver (broadcast)
    socket.on('new_trip', (data) {
      debugPrint('[SocketService] new_trip received: $data');
      if (data is Map<String, dynamic>) {
        _newTripController.add(data);
      } else if (data is Map) {
        _newTripController.add(Map<String, dynamic>.from(data));
      } else if (data is String) {
        try {
          _newTripController.add(jsonDecode(data) as Map<String, dynamic>);
        } catch (_) {
          debugPrint('[SocketService] Failed to parse new_trip data');
        }
      }
    });

    // List of trips (response to get_trips or initial connect)
    socket.on('trips_list', (data) {
      debugPrint('[SocketService] trips_list received');
      if (data is Map) {
        _emitTripsList(data);
      } else if (data is String) {
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map) _emitTripsList(decoded);
        } catch (_) {
          debugPrint('[SocketService] Failed to parse trips_list data');
        }
      }
    });

    // Booking confirmation (for the passenger who booked)
    socket.on('booking_confirmed', (data) {
      debugPrint('[SocketService] booking_confirmed received: $data');
      if (data is Map<String, dynamic>) {
        _bookingConfirmedController.add(data);
      } else if (data is String) {
        try {
          _bookingConfirmedController.add(
            jsonDecode(data) as Map<String, dynamic>,
          );
        } catch (_) {
          debugPrint('[SocketService] Failed to parse booking_confirmed data');
        }
      }
    });

    // Trip updated (broadcast when a trip is booked / status changes)
    socket.on('trip_updated', (data) {
      debugPrint('[SocketService] trip_updated received: $data');
      if (data is Map<String, dynamic>) {
        _tripUpdatedController.add(data);
      } else if (data is String) {
        try {
          _tripUpdatedController.add(jsonDecode(data) as Map<String, dynamic>);
        } catch (_) {
          debugPrint('[SocketService] Failed to parse trip_updated data');
        }
      }
    });

    socket.on('passenger_booked', (data) {
      debugPrint('[SocketService] passenger_booked received: $data');
      if (data is Map<String, dynamic>) {
        _passengerBookedController.add(data);
      } else if (data is Map) {
        _passengerBookedController.add(Map<String, dynamic>.from(data));
      } else if (data is String) {
        try {
          _passengerBookedController.add(
            jsonDecode(data) as Map<String, dynamic>,
          );
        } catch (_) {
          debugPrint('[SocketService] Failed to parse passenger_booked data');
        }
      }
    });

    socket.on('booking_decision', (data) {
      debugPrint('[SocketService] booking_decision received: $data');
      if (data is Map<String, dynamic>) {
        _bookingDecisionController.add(data);
      } else if (data is String) {
        try {
          _bookingDecisionController.add(
            jsonDecode(data) as Map<String, dynamic>,
          );
        } catch (_) {
          debugPrint('[SocketService] Failed to parse booking_decision data');
        }
      }
    });
    socket.on('booking_message', (data) {
      if (data is Map) _bookingMessageController.add(Map<String, dynamic>.from(data));
    });

    // Trip deleted (broadcast when a driver removes a trip)
    socket.on('trip_deleted', (data) {
      debugPrint('[SocketService] trip_deleted received: $data');
      if (data is Map<String, dynamic>) {
        _tripDeletedController.add(data);
      } else if (data is Map) {
        _tripDeletedController.add(Map<String, dynamic>.from(data));
      } else if (data is String) {
        try {
          _tripDeletedController.add(jsonDecode(data) as Map<String, dynamic>);
        } catch (_) {
          debugPrint('[SocketService] Failed to parse trip_deleted data');
        }
      }
    });

    socket.on('trip_completed', (data) {
      if (data is Map<String, dynamic>) {
        _tripCompletedController.add(data);
      } else if (data is Map) {
        _tripCompletedController.add(Map<String, dynamic>.from(data));
      }
    });

    socket.on('review_created', (data) {
      if (data is Map<String, dynamic>) {
        _reviewCreatedController.add(data);
      } else if (data is Map) {
        _reviewCreatedController.add(Map<String, dynamic>.from(data));
      }
    });

    // Server error messages
    socket.on('error', (data) {
      if (data is Map<String, dynamic>) {
        if (ApiService.apiErrorCode(data) == 'DRIVER_VERIFICATION_REQUIRED') {
          ApiService.handleGuardResponse(data);
          return;
        }
        final msg = data['message']?.toString() ?? tr('Хатогии номаълум');
        _errorController.add(msg);
      } else if (data is String) {
        try {
          final decoded = jsonDecode(data) as Map<String, dynamic>;
          if (ApiService.apiErrorCode(decoded) == 'DRIVER_VERIFICATION_REQUIRED') {
            ApiService.handleGuardResponse(decoded);
            return;
          }
          final msg = decoded['message']?.toString() ?? tr('Хатогии номаълум');
          _errorController.add(msg);
        } catch (_) {
          _errorController.add(data);
        }
      }
    });
  }

  void _scheduleReconnect() {
    if (_manualDisconnect || _lastUserId == null || _reconnectTimer != null) return;
    _reconnectTimer = Timer(Duration(seconds: _reconnectDelaySeconds), () async {
      _reconnectTimer = null;
      final oldSocket = _socket;
      _socket = null;
      oldSocket?.dispose();
      _reconnectDelaySeconds = (_reconnectDelaySeconds * 2).clamp(2, 15).toInt();
      await connect(url: _lastUrl, userId: _lastUserId!, role: _lastRole!);
    });
  }

  void _emitTripsList(Map<dynamic, dynamic> data) {
    final trips = data['trips'];
    if (trips is List) {
      _tripsListController.add(
        trips
            .whereType<Map>()
            .map((trip) => Map<String, dynamic>.from(trip))
            .toList(),
      );
    }
  }

  /// Emits a `new_order` event to the server.
  void sendNewOrder(Map<String, dynamic> orderData) {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot send new_order — not connected');
      return;
    }
    _socket!.emit('new_order', orderData);
    debugPrint('[SocketService] Emitted new_order: $orderData');
  }

  /// Emits an `accept_order` event to the server.
  void acceptOrder({
    required String orderId,
    required Map<String, dynamic> driverData,
  }) {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot accept_order — not connected');
      return;
    }
    final payload = {'order_id': orderId, ...driverData};
    _socket!.emit('accept_order', payload);
    debugPrint('[SocketService] Emitted accept_order: $payload');
  }

  /// Emits an `update_location` event to the server.
  void updateLocation({
    required double lat,
    required double lng,
    String? orderId,
  }) {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot update_location — not connected');
      return;
    }
    final payload = <String, dynamic>{
      'lat': lat,
      'lng': lng,
      if (orderId != null) 'order_id': orderId,
    };
    _socket!.emit('update_location', payload);
    debugPrint('[SocketService] Emitted update_location: $payload');
  }

  /// Emits a `post_trip` event so a driver can announce a new trip.
  ///
  /// Returns `true` when the event was handed to the socket (i.e. we were
  /// connected), `false` when the trip could not be sent — callers can then
  /// fall back to the REST endpoint (`ApiService.postTrip`).
  ///
  /// An optional [ack] callback receives the server acknowledgement
  /// (`{"ok": true, "trip": {...}}` on success).
  Future<bool> postTrip(
    Map<String, dynamic> tripData, {
    void Function(dynamic)? ack,
  }) async {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot post_trip — not connected');
      return false;
    }
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      debugPrint('[SocketService] Cannot post_trip: Firebase token unavailable');
      return false;
    }
    final payload = {...tripData, 'token': token};
    if (ack != null) {
      _socket!.emitWithAck('post_trip', payload, ack: ack);
    } else {
      _socket!.emit('post_trip', payload);
    }
    debugPrint('[SocketService] Emitted post_trip: ${tripData.keys.toList()}');
    return true;
  }

  /// Emits a `get_trips` event to request active trips (optionally filtered).
  void getTrips({String? from, String? to}) {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot get_trips — not connected');
      return;
    }
    final payload = <String, dynamic>{};
    if (from != null && from.trim().isNotEmpty) payload['from'] = from.trim();
    if (to != null && to.trim().isNotEmpty) payload['to'] = to.trim();
    _socket!.emit('get_trips', payload);
    debugPrint('[SocketService] Emitted get_trips: $payload');
  }

  /// Emits a `book_trip` event and waits for the server acknowledgement.
  Future<Map<String, dynamic>> bookTrip({
    required String tripId,
    String? passengerName,
    String? passengerPhone,
  }) async {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot book_trip — not connected');
      return {'ok': false, 'error': tr('Бо сервер пайваст нест')};
    }
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(true);
    if (token == null || token.isEmpty) {
      return {'ok': false, 'error': tr('Барои идома ворид шавед')};
    }
    final payload = <String, dynamic>{
      'trip_id': tripId,
      'token': token,
      if (passengerName != null) 'passenger_name': passengerName,
      if (passengerPhone != null) 'passenger_phone': passengerPhone,
    };
    final result = Completer<Map<String, dynamic>>();
    _socket!.emitWithAck(
      'book_trip',
      payload,
      ack: (response) {
        if (result.isCompleted) return;
        if (response is Map) {
          result.complete(Map<String, dynamic>.from(response));
        } else {
          result.complete({'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')});
        }
      },
    );
    debugPrint('[SocketService] Emitted book_trip: $payload');
    try {
      return await result.future.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      return {'ok': false, 'error': tr('Дархости брон сари вақт ҷавоб нагирифт')};
    }
  }

  /// Emits a `delete_trip` event so the driver can remove one of their trips.
  ///
  /// The server deletes the trip and broadcasts `trip_deleted`
  /// (`{"id": <trip_id>}`) to all connected users. An optional [ack] callback
  /// receives the server acknowledgement (`{"ok": true, "id": ...}`).
  Future<bool> deleteTrip(String tripId, {void Function(dynamic)? ack}) async {
    if (!_isConnected || _socket == null) {
      debugPrint('[SocketService] Cannot delete_trip — not connected');
      return false;
    }
    final idToken = await ApiService.firebaseIdToken();
    if (idToken == null || idToken.isEmpty) return false;
    final payload = {'trip_id': tripId, 'id_token': idToken};
    if (ack != null) {
      _socket!.emitWithAck('delete_trip', payload, ack: ack);
    } else {
      _socket!.emit('delete_trip', payload);
    }
    debugPrint('[SocketService] Emitted delete_trip: $payload');
    return true;
  }

  Future<Map<String, dynamic>> endTrip({required String tripId}) async {
    final idToken = await ApiService.firebaseIdToken();
    if (idToken == null || idToken.isEmpty) {
      return {'ok': false, 'error': tr('Санҷиши ҳисоб дастрас нест')};
    }
    if (!_isConnected || _socket == null) {
      return {'ok': false, 'error': tr('Бо сервер пайваст нест')};
    }
    final completer = Completer<Map<String, dynamic>>();
    _socket!.emitWithAck(
      'end_trip_broadcast',
      {'trip_id': tripId, 'id_token': idToken},
      ack: (response) {
        if (completer.isCompleted) return;
        completer.complete(
          response is Map
              ? Map<String, dynamic>.from(response)
              : {'ok': false, 'error': tr('Ҷавоби нодуруст аз сервер')},
        );
      },
    );
    try {
      return await completer.future.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      return {'ok': false, 'error': tr('Анҷоми сафар сари вақт ҷавоб нагирифт')};
    }
  }

  /// Disconnects from the server and cleans up resources.
  void disconnect() {
    _manualDisconnect = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _connectTimeout?.cancel();
    _connectTimeout = null;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
    _connectionStatusController.add(false);
    debugPrint('[SocketService] Disposed');
  }

  /// Closes all stream controllers. Call when the app is shutting down.
  void dispose() {
    disconnect();
    _newOrderController.close();
    _orderAcceptedController.close();
    _locationUpdateController.close();
    _connectionStatusController.close();
    _newTripController.close();
    _tripsListController.close();
    _bookingConfirmedController.close();
    _tripUpdatedController.close();
    _passengerBookedController.close();
    _bookingDecisionController.close();
    _bookingMessageController.close();
    _tripDeletedController.close();
    _tripCompletedController.close();
    _reviewCreatedController.close();
    _errorController.close();
  }
}
