import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'web_alert_bridge.dart';

class OrderAlertEvent {
  final String id;
  final String orderId;
  final String title;
  final String body;
  final bool isNewOrder;
  final DateTime timestamp;

  const OrderAlertEvent({
    required this.id,
    required this.orderId,
    required this.title,
    required this.body,
    required this.isNewOrder,
    required this.timestamp,
  });
}

class _TrackedOrderState {
  final int status;
  final String driverId;
  final bool hasPickedUp;

  const _TrackedOrderState({
    required this.status,
    required this.driverId,
    required this.hasPickedUp,
  });
}

/// Service global temps réel d'alertes commandes (bip sonore Web Audio réglable + notification navigateur + historique).
class OrderAlertService extends ChangeNotifier {
  OrderAlertService._();
  static final OrderAlertService instance = OrderAlertService._();

  static const String _storagePrefix = 'of_admin_alert_';

  StreamSubscription<QuerySnapshot>? _subscription;
  final Map<String, _TrackedOrderState> _knownOrders = <String, _TrackedOrderState>{};
  final List<OrderAlertEvent> _recentAlerts = <OrderAlertEvent>[];

  bool _hasInitialSnapshot = false;
  bool _prefsLoaded = false;
  void Function(OrderAlertEvent)? _onAlertCallback;

  bool _soundEnabled = true;
  double _volume = 0.85;
  double _beepDurationSec = 1.2;
  bool _notifyNewOrders = true;
  bool _notifyStatusChanges = true;
  bool _browserNotificationsEnabled = true;
  bool _audioBlocked = false;
  int _unreadCount = 0;

  bool get soundEnabled => _soundEnabled;
  double get volume => _volume;
  double get beepDurationSec => _beepDurationSec;
  bool get notifyNewOrders => _notifyNewOrders;
  bool get notifyStatusChanges => _notifyStatusChanges;
  bool get browserNotificationsEnabled => _browserNotificationsEnabled;
  bool get audioBlocked => _audioBlocked;
  int get unreadCount => _unreadCount;
  List<OrderAlertEvent> get recentAlerts => List<OrderAlertEvent>.unmodifiable(_recentAlerts);
  String get browserPermission => getWebNotificationPermission();

  void _ensurePrefsLoaded() {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    _soundEnabled = _readBool('sound_enabled', true);
    _volume = (_readDouble('volume', 0.85)).clamp(0.0, 1.0);
    _beepDurationSec = (_readDouble('beep_duration_sec', 1.2)).clamp(0.2, 5.0);
    _notifyNewOrders = _readBool('notify_new_orders', true);
    _notifyStatusChanges = _readBool('notify_status_changes', true);
    _browserNotificationsEnabled = _readBool('browser_notif_enabled', true);
  }

  bool _readBool(String key, bool fallback) {
    final raw = readWebStorage('$_storagePrefix$key');
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    return fallback;
  }

  double _readDouble(String key, double fallback) {
    final raw = readWebStorage('$_storagePrefix$key');
    if (raw == null) return fallback;
    return double.tryParse(raw) ?? fallback;
  }

  void setSoundEnabled(bool value) {
    _ensurePrefsLoaded();
    _soundEnabled = value;
    writeWebStorage('$_storagePrefix${'sound_enabled'}', value.toString());
    if (value) {
      unlockWebAudio();
    }
    notifyListeners();
  }

  void setVolume(double value) {
    _ensurePrefsLoaded();
    _volume = value.clamp(0.0, 1.0);
    writeWebStorage('$_storagePrefix${'volume'}', _volume.toStringAsFixed(2));
    notifyListeners();
  }

  void setBeepDurationSec(double value) {
    _ensurePrefsLoaded();
    _beepDurationSec = value.clamp(0.2, 5.0);
    writeWebStorage('$_storagePrefix${'beep_duration_sec'}', _beepDurationSec.toStringAsFixed(2));
    notifyListeners();
  }

  void setNotifyNewOrders(bool value) {
    _ensurePrefsLoaded();
    _notifyNewOrders = value;
    writeWebStorage('$_storagePrefix${'notify_new_orders'}', value.toString());
    notifyListeners();
  }

  void setNotifyStatusChanges(bool value) {
    _ensurePrefsLoaded();
    _notifyStatusChanges = value;
    writeWebStorage('$_storagePrefix${'notify_status_changes'}', value.toString());
    notifyListeners();
  }

  void setBrowserNotificationsEnabled(bool value) {
    _ensurePrefsLoaded();
    _browserNotificationsEnabled = value;
    writeWebStorage('$_storagePrefix${'browser_notif_enabled'}', value.toString());
    notifyListeners();
  }

  Future<String> requestBrowserPermission() async {
    final perm = await requestWebNotificationPermission();
    notifyListeners();
    return perm;
  }

  bool testBeep({bool isNewOrder = true}) {
    _ensurePrefsLoaded();
    unlockWebAudio();
    final played = playWebBeep(
      volume: _volume,
      durationSec: _beepDurationSec,
      isNewOrder: isNewOrder,
    );
    _audioBlocked = !played && _soundEnabled;
    notifyListeners();
    return played;
  }

  void markAllRead() {
    if (_unreadCount == 0) return;
    _unreadCount = 0;
    notifyListeners();
  }

  void startListening({
    void Function(OrderAlertEvent)? onAlert,
  }) {
    _ensurePrefsLoaded();
    _onAlertCallback = onAlert;
    if (_subscription != null) return;

    _hasInitialSnapshot = false;
    _knownOrders.clear();

    _subscription = FirebaseFirestore.instance
        .collection('orders')
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .listen(
      _handleSnapshot,
      onError: (e) {
        debugPrint('OrderAlertService snapshot error: $e');
      },
    );
  }

  void _handleSnapshot(QuerySnapshot snapshot) {
    if (!_hasInitialSnapshot) {
      for (final doc in snapshot.docs) {
        _knownOrders[doc.id] = _extractState(doc.data() as Map<String, dynamic>? ?? const {});
      }
      _hasInitialSnapshot = true;
      return;
    }

    for (final change in snapshot.docChanges) {
      if (change.type == DocumentChangeType.removed) {
        continue;
      }

      final docId = change.doc.id;
      final data = change.doc.data() as Map<String, dynamic>? ?? const {};
      final current = _extractState(data);
      final shortId = _shortOrderCode(docId);
      final rawResto = (data['restaurantName'] as String? ?? 'Restaurant').split('·').first.trim();
      final restoName = rawResto.isNotEmpty ? rawResto : 'Restaurant';
      final customerName = (data['customerName'] as String? ?? 'Client').trim();
      final totalAmount = (data['totalAmount'] as num?)?.toDouble() ?? 0.0;

      if (change.type == DocumentChangeType.added && !_knownOrders.containsKey(docId)) {
        _knownOrders[docId] = current;
        final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
        final isRecent = createdAt == null || DateTime.now().difference(createdAt).inMinutes.abs() <= 15;
        if (_notifyNewOrders && (current.status == 0 || isRecent)) {
          _emitAlert(
            orderId: docId,
            title: 'Nouvelle commande #$shortId',
            body: '$customerName • $restoName (${totalAmount.toStringAsFixed(2)} €)',
            isNewOrder: true,
          );
        }
        continue;
      }

      final prev = _knownOrders[docId];
      _knownOrders[docId] = current;
      if (prev == null || !_notifyStatusChanges) continue;

      if (current.status != prev.status) {
        _emitAlert(
          orderId: docId,
          title: 'Statut #$shortId : ${_statusLabel(current.status)}',
          body: '$restoName • $customerName',
          isNewOrder: false,
        );
      } else if (prev.driverId.isEmpty && current.driverId.isNotEmpty) {
        final driverName = (data['driverName'] as String? ?? 'Un livreur').trim();
        _emitAlert(
          orderId: docId,
          title: 'Livreur assigné #$shortId',
          body: '$driverName a accepté la course ($restoName)',
          isNewOrder: false,
        );
      } else if (!prev.hasPickedUp && current.hasPickedUp) {
        _emitAlert(
          orderId: docId,
          title: 'Commande récupérée #$shortId',
          body: 'Le livreur est en route vers $customerName',
          isNewOrder: false,
        );
      }
    }
  }

  void _emitAlert({
    required String orderId,
    required String title,
    required String body,
    required bool isNewOrder,
  }) {
    final event = OrderAlertEvent(
      id: '${orderId}_${DateTime.now().millisecondsSinceEpoch}',
      orderId: orderId,
      title: title,
      body: body,
      isNewOrder: isNewOrder,
      timestamp: DateTime.now(),
    );

    if (_soundEnabled) {
      final played = playWebBeep(
        volume: _volume,
        durationSec: _beepDurationSec,
        isNewOrder: isNewOrder,
      );
      _audioBlocked = !played;
    }

    if (_browserNotificationsEnabled) {
      showWebBrowserNotification(
        title: title,
        body: body,
        tag: 'openfood_$orderId',
      );
    }

    _unreadCount++;
    _recentAlerts.insert(0, event);
    if (_recentAlerts.length > 30) {
      _recentAlerts.removeLast();
    }
    notifyListeners();
    _onAlertCallback?.call(event);
  }

  _TrackedOrderState _extractState(Map<String, dynamic> data) {
    final status = (data['status'] as num?)?.toInt() ?? 0;
    final driverId = (data['driverId'] as String? ?? data['livreurId'] as String? ?? '').trim();
    final hasPickedUp = data['pickedUpAt'] != null;
    return _TrackedOrderState(
      status: status,
      driverId: driverId,
      hasPickedUp: hasPickedUp,
    );
  }

  String _shortOrderCode(String id) {
    if (id.length <= 4) return id.toUpperCase();
    return id.substring(id.length - 4).toUpperCase();
  }

  String _statusLabel(int status) {
    switch (status) {
      case 0:
        return 'En attente';
      case 1:
        return 'En préparation';
      case 2:
        return 'Prête / En livraison';
      case 3:
        return 'Livrée';
      case 4:
        return 'Annulée';
      default:
        return 'Mise à jour';
    }
  }

  void stopListening() {
    _subscription?.cancel();
    _subscription = null;
    _onAlertCallback = null;
  }
}
