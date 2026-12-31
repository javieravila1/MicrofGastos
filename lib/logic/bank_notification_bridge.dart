import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'bank_notification_parser.dart';

/// Puente Dart hacia `MainActivity.kt` y `BankNotificationListenerService`.
class BankNotificationBridge {
  const BankNotificationBridge();

  static const _methodChannel = MethodChannel(
    'com.microfgastos/bank_notifications',
  );
  static const _eventChannel = EventChannel(
    'com.microfgastos/bank_notifications_events',
  );

  bool get isSupported => Platform.isAndroid;

  Future<bool> isNotificationAccessGranted() async {
    if (!isSupported) return false;
    try {
      final granted = await _methodChannel.invokeMethod<bool>(
        'isNotificationAccessGranted',
      );
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isListenerConnected() async {
    if (!isSupported) return false;
    try {
      final connected = await _methodChannel.invokeMethod<bool>(
        'isListenerConnected',
      );
      return connected ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestRebind({bool forceToggle = false}) async {
    if (!isSupported) return false;
    try {
      final ok = await _methodChannel.invokeMethod<bool>('requestRebind', {
        'forceToggle': forceToggle,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openNotificationAccessSettings() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('openNotificationAccessSettings');
    } catch (_) {}
  }

  Future<void> openAppDetailsSettings() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('openAppDetailsSettings');
    } catch (_) {}
  }

  Future<void> openAutostartSettings() async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('openAutostartSettings');
    } catch (_) {}
  }

  Future<bool> testQuickReplyPrompt() async {
    if (!isSupported) return false;
    try {
      final shown = await _methodChannel.invokeMethod<bool>(
        'testQuickReplyPrompt',
      );
      return shown ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncConfig({
    required bool enabled,
    required List<String> packages,
    bool smsEmailEnabled = true,
  }) async {
    if (!isSupported) return;
    try {
      await _methodChannel.invokeMethod<void>('syncConfig', {
        'enabled': enabled,
        'packages': packages,
        'smsEmailEnabled': smsEmailEnabled,
      });
    } catch (_) {}
  }

  Future<bool> showCapturedNotification({
    required String title,
    required String body,
    int expenseId = -1,
  }) async {
    if (!isSupported) return false;
    try {
      final shown = await _methodChannel.invokeMethod<bool>(
        'showCapturedNotification',
        {'title': title, 'body': body, 'expenseId': expenseId},
      );
      return shown ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<List<RawBankNotification>> drainPendingEvents() async {
    if (!isSupported) return const [];
    try {
      final rawList = await _methodChannel.invokeMethod<List<dynamic>>(
        'drainPendingEvents',
      );
      if (rawList == null || rawList.isEmpty) return const [];
      return rawList
          .whereType<Map<dynamic, dynamic>>()
          .map(_mapEvent)
          .whereType<RawBankNotification>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Stream<RawBankNotification> liveEvents() {
    if (!isSupported) return const Stream.empty();
    return _eventChannel
        .receiveBroadcastStream()
        .where((e) => e is Map)
        .map((e) => _mapEvent(e as Map<dynamic, dynamic>))
        .where((e) => e != null)
        .cast<RawBankNotification>();
  }

  RawBankNotification? _mapEvent(Map<dynamic, dynamic> raw) {
    final packageName = (raw['packageName'] as String?)?.trim() ?? '';
    final title = (raw['title'] as String?)?.trim() ?? '';
    final body = (raw['body'] as String?)?.trim() ?? '';
    final ts =
        (raw['timestampMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;
    if (packageName.isEmpty) return null;
    return RawBankNotification(
      packageName: packageName,
      title: title,
      body: body,
      timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
    );
  }
}
