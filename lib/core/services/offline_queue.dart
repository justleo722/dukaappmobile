import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Offline outbox for everyday actions (sales, payments, expenses, restock…).
///
/// When such a POST fails because there is no connection, ApiService saves it
/// here and answers "saved offline". The queue is sent in order when the
/// connection returns, when the app starts, and every 30 seconds. Each action
/// carries a `client_request_id`; the server keeps the first answer for that
/// id, so an action sent twice is still recorded once.
///
/// Items belong to the shop that was active when they were saved and are only
/// sent while that shop is active (its token sends them to the right shop).
class OfflineQueue {
  OfflineQueue._();
  static final OfflineQueue instance = OfflineQueue._();

  static const _key = 'offline_outbox_v1';
  static const _failedKey = 'offline_outbox_failed_v1';

  /// Active shop (set by AuthRepository after sign-in / shop switch / restore).
  static String currentShopId = '';

  /// Sends one queued POST; returns the server's JSON body. Set by ApiService.
  Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body)? sender;

  /// Shown after a sync (toast); set by the app shell.
  void Function(String message, {bool isError})? notify;

  final _countController = StreamController<int>.broadcast();

  /// Number of actions waiting (for a "pending" badge).
  Stream<int> get pendingCount => _countController.stream;

  Timer? _timer;
  bool _flushing = false;

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => flush());
    unawaited(flush());
  }

  Future<List<Map<String, dynamic>>> _read(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(String key, List<Map<String, dynamic>> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(items));
    if (key == _key) _countController.add(items.length);
  }

  Future<int> count() async => (await _read(_key)).length;

  /// Queue an action; returns the answer the screen gets right away.
  Future<Map<String, dynamic>> add(String path, Map<String, dynamic> body, {String label = ''}) async {
    final items = await _read(_key);
    final id = (body['client_request_id'] ?? '').toString();
    items.add({
      'id': id,
      'path': path,
      'body': body,
      'shop_id': currentShopId,
      'label': label,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _write(_key, items);
    return {
      'status': 'success',
      'offline': true,
      'message': 'Saved offline. It will be sent when the internet is back.',
    };
  }

  /// Send everything waiting for the active shop, oldest first. Stops at the
  /// first network failure (still offline); a refused action (e.g. not enough
  /// stock) is moved to the failed list so it doesn't block the rest.
  Future<void> flush() async {
    if (_flushing || sender == null || currentShopId.isEmpty) return;
    _flushing = true;
    var sent = 0;
    final refused = <String>[];
    try {
      var items = await _read(_key);
      for (final item in List<Map<String, dynamic>>.from(items)) {
        if ((item['shop_id'] ?? '') != currentShopId) continue;
        Map<String, dynamic> res;
        try {
          res = await sender!(item['path'].toString(), Map<String, dynamic>.from(item['body'] as Map));
        } catch (e) {
          debugPrint('[OfflineQueue] still offline: $e');
          break; // keep it and the rest for the next try
        }
        items = await _read(_key);
        items.removeWhere((x) => x['id'] == item['id']);
        await _write(_key, items);
        final status = (res['status'] ?? '').toString().toLowerCase();
        if (status == 'success' || status == '1' || status == 'true' || res['status'] == true) {
          sent++;
        } else {
          final failed = await _read(_failedKey);
          failed.add({...item, 'error': res['message']?.toString() ?? 'Refused'});
          await _write(_failedKey, failed.length > 50 ? failed.sublist(failed.length - 50) : failed);
          refused.add('${item['label'] ?? ''}: ${res['message'] ?? 'refused'}'.trim());
        }
      }
    } finally {
      _flushing = false;
    }
    if (sent > 0) notify?.call('$sent offline record(s) synced.');
    if (refused.isNotEmpty) notify?.call('Not synced: ${refused.join('; ')}', isError: true);
  }
}
