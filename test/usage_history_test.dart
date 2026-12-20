import 'dart:async';
import 'dart:convert';

import 'package:aquara_mobile/screens/usage_history_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/services/usage_history_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

void main() {
  late SessionService session;
  Future<void> signIn() async {
    SharedPreferences.setMockInitialValues({});
    session = SessionService(store: FakeTokenStore());
    await session.saveIfCurrent('user-a', user: {'id': 1, 'name': 'A'});
  }

  ApiService apiFor(Future<http.Response> Function(http.Request) handler) =>
      ApiService(
        session: session,
        client: ApiClient(
          session: session,
          baseUrl: Uri.parse('https://example.test/api'),
          clientFactory: () => MockClient(handler),
        ),
      );

  http.Response ok(Object data, {bool list = false}) => http.Response(
    jsonEncode({
      'success': true,
      'data': data,
      if (list) 'meta': {'has_more': false},
    }),
    200,
  );

  final entry = {
    'id': 8,
    'created_at': '2026-12-12T08:30:00Z',
    'disease_detected': 'Tidak terdeteksi',
    'water_quality_status': null,
    'has_photo': true,
  };

  testWidgets(
    'small dark screen: opens saved detail, then handles deletion on refresh',
    (tester) async {
      await signIn();
      await tester.binding.setSurfaceSize(const Size(320, 660));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var deleted = false;
      final api = apiFor((request) async {
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer user-a');
        return switch (request.url.path) {
          '/api/ai-consultations' => ok(deleted ? [] : [entry], list: true),
          '/api/ai-consultations/8' when !deleted => ok(entry),
          '/api/ai-consultations/8' ||
          '/api/ai-consultations/8/photo' => http.Response('{}', 404),
          _ => throw StateError('Unexpected request'),
        };
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(1.4)),
            child: child!,
          ),
          home: UsageHistoryScreen(api: api, kind: UsageHistory.photo),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tidak terdeteksi'));
      await tester.pumpAndSettle();
      expect(find.text('Foto tidak tersedia'), findsOneWidget);
      expect(find.text('Tidak tersedia'), findsWidgets);
      deleted = true;
      await tester.tap(find.byTooltip('Muat ulang'));
      await tester.pumpAndSettle();
      expect(
        find.text('Riwayat analisis ini sudah tidak tersedia.'),
        findsOneWidget,
      );
      expect(find.text('Tidak terdeteksi'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Belum ada riwayat.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late private response does not render after account changes', (
    tester,
  ) async {
    await signIn();
    final pending = Completer<http.Response>();
    var sent = false;
    final api = apiFor((request) async {
      if (request.url.path != '/api/ai-consultations') {
        return ok([], list: true);
      }
      sent = true;
      return pending.future;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: UsageHistoryScreen(api: api, kind: UsageHistory.photo),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(sent, isTrue);
    await session.saveIfCurrent('user-b', user: {'id': 2, 'name': 'B'});
    pending.complete(ok([entry], list: true));
    await tester.pumpAndSettle();
    expect(find.text('Tidak terdeteksi'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
