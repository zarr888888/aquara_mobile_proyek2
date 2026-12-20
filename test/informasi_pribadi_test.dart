import 'dart:async';
import 'dart:convert';

import 'package:aquara_mobile/screens/informasi_pribadi_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

void main() {
  late SessionService session;
  late List<http.Request> calls;

  void initialize() {
    SharedPreferences.setMockInitialValues({});
    session = SessionService(store: FakeTokenStore());
    calls = [];
  }

  ApiService api(Future<http.Response> Function() response) => ApiService(
    session: session,
    client: ApiClient(
      baseUrl: Uri.parse('https://test.example/api'),
      session: session,
      clientFactory: () => MockClient((request) {
        calls.add(request);
        return response();
      }),
    ),
  );

  Future<void> signIn() =>
      session.saveIfCurrent('1|test', user: {'id': 1, 'name': 'Nama lama'});

  const number = '081234567890';
  const address = 'member@example.test';
  for (final (label, email, phone, showEmail, showPhone) in [
    ('WA saja', ' wa_demo@samudera.invalid ', number, false, true),
    ('email saja', address, ' GL1790668800 ', true, false),
    ('keduanya', address, number, true, true),
    ('kosong', '  ', null, false, false),
  ]) {
    testWidgets('profil privat baca saja: $label', (tester) async {
      initialize();
      await signIn();
      final service = api(
        () async => http.Response(
          jsonEncode({
            'id': 1,
            'name': 'Nama terkini',
            'email': email,
            'phone': phone,
          }),
          200,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: InformasiPribadiScreen(api: service)),
      );
      await tester.pumpAndSettle();
      expect(calls.single.url.path, '/api/user');
      expect(calls.single.method, 'GET');
      expect(calls.single.headers['authorization'], 'Bearer 1|test');
      expect(find.text('Nama Lengkap'), findsOneWidget);
      expect(find.text('Nama terkini'), findsOneWidget);
      expect(find.text('Nama lama'), findsNothing);
      expect(find.text('Email'), showEmail ? findsOneWidget : findsNothing);
      expect(find.text(address), showEmail ? findsOneWidget : findsNothing);
      expect(
        find.text('Nomor WhatsApp'),
        showPhone ? findsOneWidget : findsNothing,
      );
      expect(find.text(number), showPhone ? findsOneWidget : findsNothing);
      expect(find.text('Simpan'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await session.dispose();
    });
  }

  testWidgets('pengunjung yang membuka langsung tidak meminta profil', (
    tester,
  ) async {
    initialize();
    final service = api(() async => http.Response('{}', 500));
    await tester.pumpWidget(
      MaterialApp(home: InformasiPribadiScreen(api: service)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Informasi Pribadi'), findsNothing);
    expect(calls, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await session.dispose();
  });

  testWidgets('respons akun lama terlambat setelah pergantian akun', (
    tester,
  ) async {
    initialize();
    await signIn();
    final pending = Completer<http.Response>();
    final service = api(() => pending.future);
    await tester.pumpWidget(
      MaterialApp(home: InformasiPribadiScreen(api: service)),
    );
    await tester.pump();
    expect(calls.single.url.path, '/api/user');
    await session.saveIfCurrent('2|test', user: {'id': 2, 'name': 'Akun baru'});
    await tester.pump();
    pending.complete(http.Response('{"id":1,"name":"Rahasia lama"}', 200));
    await tester.pump();
    expect(find.text('Rahasia lama'), findsNothing);
    expect(find.text('Informasi Pribadi'), findsNothing);
    expect(session.metadata['user_id'], '2');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await session.dispose();
  });
}
