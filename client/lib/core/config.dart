import 'package:flutter/foundation.dart';

const String _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

/// 后端地址：优先 `--dart-define=API_BASE_URL=...`，
/// 否则 web 用 127.0.0.1、Android 模拟器用 10.0.2.2（指向宿主机）。
String get apiBaseUrl {
  if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
  return kIsWeb ? 'http://127.0.0.1:8000' : 'http://10.0.2.2:8000';
}
