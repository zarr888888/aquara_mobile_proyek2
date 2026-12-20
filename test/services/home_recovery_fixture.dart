import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Keep the replacement Beranda's reads separate from a feature's requests.
/// Assert the transport contract instead of dropping arbitrary extra traffic.
http.Response? homeRecoveryResponse(http.Request request) {
  final path = request.url.path;
  final body = switch (path) {
    '/api/fish-types' ||
    '/api/visitor/fish-types' => '{"status":"success","data":[]}',
    '/api/posts' || '/api/visitor/posts' => '{"success":true,"data":[]}',
    '/api/notifications/unread-count' => '{"success":true,"data":{"count":0}}',
    _ => null,
  };
  if (body == null) return null;
  expect(request.method, 'GET');
  final authorization = request.headers['Authorization'];
  if (path.startsWith('/api/visitor/')) {
    expect(authorization, isNull);
  } else {
    expect(authorization, startsWith('Bearer '));
  }
  return http.Response(body, 200);
}
