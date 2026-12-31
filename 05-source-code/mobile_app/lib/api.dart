import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// The server answered, and refused.
class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// The server could not be reached.
class OfflineException implements Exception {
  @override
  String toString() => 'Không kết nối được tới website. Kiểm tra internet hoặc địa chỉ website.';
}

/// This computer, seen from the phone (`adb reverse`) or from the emulator.
const _testHosts = {'localhost', '127.0.0.1', '10.0.2.2'};

/// Turns what the learner typed into a base address: https unless said otherwise.
String normalizeServer(String input) {
  var value = input.trim();
  if (value.isEmpty) throw const FormatException('Hãy nhập địa chỉ website.');
  if (!value.contains('://')) value = 'https://$value';
  final uri = Uri.tryParse(value);
  if (uri == null || uri.host.isEmpty || !['http', 'https'].contains(uri.scheme)) {
    throw const FormatException('Địa chỉ website không hợp lệ.');
  }
  // checked here too: Dart opens its own connections, which the network rules of Android may not cover
  if (uri.scheme == 'http' && !_testHosts.contains(uri.host)) {
    throw const FormatException('Địa chỉ phải bắt đầu bằng https:// để mật khẩu được mã hóa khi gửi đi.');
  }
  return uri.origin;
}

class Api {
  Api(this.server, {this.token, http.Client? client}) : _client = client ?? http.Client();

  static const prefix = '/slides_mobile/v1';
  static const _timeout = Duration(seconds: 30);

  final String server;
  final String? token;
  final http.Client _client;

  Future<http.Response> _guard(Future<http.Response> Function() send) async {
    try {
      return await send().timeout(_timeout);
    } on SocketException {
      throw OfflineException();
    } on TimeoutException {
      throw OfflineException();
    } on http.ClientException {
      throw OfflineException();
    } on HandshakeException {
      throw ApiException(0, 'Chứng chỉ HTTPS của website không hợp lệ.');
    }
  }

  /// Checks that [server] is an Odoo website that has the mobile module.
  Future<void> checkServer() async {
    final version = await _guard(() => _client.get(Uri.parse('$server/web/version')));
    var isOdoo = false;
    if (version.statusCode == 200) {
      try {
        isOdoo = (jsonDecode(version.body) as Map).containsKey('version_info');
      } on Object {
        isOdoo = false;
      }
    }
    if (!isOdoo) throw ApiException(version.statusCode, 'Địa chỉ này không phải website Odoo.');
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic> body = const {}]) async {
    final response = await _guard(() => _client.post(
          Uri.parse('$server$prefix$path'),
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode(body),
        ));
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      decoded = null;
    }
    if (response.statusCode == 200 && decoded is Map<String, dynamic>) return decoded;
    if (response.statusCode == 404 && decoded == null) {
      throw ApiException(404, 'Website chưa cài phần hỗ trợ ứng dụng (eLearning Mobile API).');
    }
    final message = decoded is Map && decoded['message'] is String ? decoded['message'] as String : '';
    throw ApiException(response.statusCode, message.isEmpty ? 'Website báo lỗi ${response.statusCode}.' : message);
  }

  /// Downloads a file of the website. The token goes to our own API only.
  Future<http.Response> download(String path) async {
    final response = await _guard(() => _client.get(
          Uri.parse(server).resolve(path),
          headers: {if (token != null && path.startsWith('$prefix/')) 'Authorization': 'Bearer $token'},
        ));
    if (response.statusCode != 200) {
      throw ApiException(response.statusCode, 'Không tải được một file của bài học (lỗi ${response.statusCode}).');
    }
    return response;
  }
}
