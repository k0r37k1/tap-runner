import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class DriverException implements Exception {
  DriverException(this.message);
  final String message;
  @override
  String toString() => message;
}

class RunState {
  RunState.fromJson(Map<String, dynamic> j)
    : status = j['status'] as String,
      title = j['title'] as String,
      log = (j['log'] as List).cast<String>(),
      result = j['result'] as String?;
  final String status, title;
  final List<String> log;
  final String? result;

  bool get active => status == 'running';
}

/// Client for the driver, which runs in this same process.
class Driver extends ChangeNotifier {
  Driver(this._token);
  final String _token;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  Timer? _timer;
  bool _polling = false;

  bool? connected;
  RunState? run;

  void startPolling() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
    refresh();
  }

  void stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh() async {
    if (_polling) return;
    _polling = true;
    try {
      run = await _call('GET', '/run');
      connected = true;
    } on DriverException {
      connected = false;
    } finally {
      _polling = false;
      notifyListeners();
    }
  }

  Future<void> startFlow(String name, Map<String, Object?> flow) => _post('/run/flow', {...flow, 'name': name});
  Future<void> stop() => _post('/run/stop', {});

  Future<void> _post(String path, Map<String, Object?> body) async {
    run = await _call('POST', path, body);
    notifyListeners();
  }

  Future<RunState> _call(String method, String path, [Map<String, Object?>? body]) async {
    try {
      final request = await _http.openUrl(method, Uri.parse('http://127.0.0.1:22087$path'));
      request.headers.set('X-Tap-Runner-Token', _token);
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      final text = await utf8.decodeStream(response);
      final json = _json(text);
      if (response.statusCode != 200) {
        throw DriverException(json?['errorMessage'] as String? ?? 'Fehler im Treiber');
      }
      if (json == null) throw DriverException('Fehler im Treiber');
      return RunState.fromJson(json);
    } on IOException {
      throw DriverException('Die Steuerung antwortet nicht. Starte Tap Runner neu.');
    } on TimeoutException {
      throw DriverException('Die Steuerung antwortet nicht.');
    } on FormatException {
      throw DriverException('Fehler im Treiber');
    }
  }

  Map<String, dynamic>? _json(String text) {
    if (text.isEmpty) return null;
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : null;
    } on FormatException {
      return null;
    }
  }
}
