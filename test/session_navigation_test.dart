import 'dart:async';
import 'dart:convert';
import 'package:aquara_mobile/screens/login_screen.dart';
import 'package:aquara_mobile/screens/notifikasi_screen.dart';
import 'package:aquara_mobile/screens/otp_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/auth_cooldown.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/session_boundary.dart';
import 'package:aquara_mobile/widgets/home_news_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/fake_token_store.dart';

class _Observer extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => pushes++;
}

void main() {
  late SessionService session;
  late ApiService api;
  void initialize() {
    SharedPreferences.setMockInitialValues({});
    session = SessionService(store: FakeTokenStore());
    api = ApiService(session: session);
  }

  testWidgets('guest news preview cannot replace successful login route', (
    tester,
  ) async {
    initialize();
    final key = GlobalKey<NavigatorState>();
    final observer = _Observer();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        navigatorObservers: [observer],
        home: SessionBoundary(
          api: api,
          private: false,
          builder: (_) => Scaffold(
            body: HomeNewsPreview(api: api, openPage: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    key.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Login route')),
      ),
    );
    await tester.pumpAndSettle();
    await session.saveIfCurrent('synthetic', user: {'id': 1, 'name': 'Buyer'});
    key.currentState!.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Authenticated home')),
      ),
      (_) => false,
    );
    await tester.pumpAndSettle();
    expect(
      observer.pushes,
      3,
      reason:
          'Guest home → login → authenticated home; unexpected LoginScreen: ${find.byType(LoginScreen).evaluate().length}',
    );
    expect(find.text('Authenticated home'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await session.dispose();
  });

  testWidgets('parallel private 401 clears data and Back cannot restore A', (
    tester,
  ) async {
    initialize();
    await session.saveIfCurrent('A', user: {'id': 1, 'name': 'A'});
    final response = Completer<http.Response>();
    var calls = 0;
    final sent = Completer<void>();
    final client = ApiClient(
      baseUrl: Uri.parse('https://example.test/api'),
      session: session,
      clientFactory: () => MockClient((_) {
        if (++calls == 2) sent.complete();
        return response.future;
      }),
    );
    final key = GlobalKey<NavigatorState>();
    final observer = _Observer();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        navigatorObservers: [observer],
        home: SessionBoundary(
          api: api,
          builder: (_) => const Scaffold(body: Text('private A')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('private A'), findsOneWidget);
    final first = client.get('user');
    final second = client.get('notifications');
    await tester.pump();
    expect(sent.isCompleted, true);
    response.complete(http.Response('{}', 401));
    await tester.pump();
    await Future.wait([first, second]);
    await tester.pumpAndSettle();
    expect(session.metadata, isEmpty);
    expect(find.text('private A', skipOffstage: false), findsNothing);
    expect(find.text('Hallo, Pengunjung'), findsOneWidget);
    expect(observer.pushes, 2);
    expect(key.currentState!.canPop(), false);
    await key.currentState!.maybePop();
    expect(find.text('private A', skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await session.dispose();
  });

  testWidgets(
    'direct private route denied before child creation; public guest allowed',
    (tester) async {
      initialize();
      final key = GlobalKey<NavigatorState>();
      var privateBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: key,
          home: SessionBoundary(
            api: api,
            private: false,
            builder: (_) => const Scaffold(body: Text('public guest')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('public guest'), findsOneWidget);
      key.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => SessionBoundary(
            api: api,
            builder: (_) {
              privateBuilds++;
              return const Text('notification target');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(privateBuilds, 0);
      expect(find.text('Login diperlukan'), findsOneWidget);
      await tester.tap(find.text('Tidak, Lanjut Akses Pengunjung'));
      await tester.pumpAndSettle();
      expect(privateBuilds, 0);
      expect(find.text('public guest'), findsOneWidget);
      expect(await key.currentState!.maybePop(), false);
      await tester.pumpWidget(const SizedBox());
      await session.dispose();
    },
  );

  testWidgets(
    'profile refresh retains screen; account replacement removes old subtree',
    (tester) async {
      initialize();
      await session.saveIfCurrent('A', user: {'id': 1, 'name': 'A'});
      final owner = await session.snapshot();
      await tester.pumpWidget(
        MaterialApp(
          home: SessionBoundary(
            api: api,
            builder: (_) =>
                Scaffold(body: Text(session.metadata['user_name']!)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await session.updateMetadata(owner, {'id': 1, 'name': 'updated A'});
      await tester.pumpAndSettle();
      expect(find.text('updated A'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      await session.saveIfCurrent('B', user: {'id': 2, 'name': 'B'});
      await tester.pumpAndSettle();
      expect(find.text('updated A', skipOffstage: false), findsNothing);
      expect(session.metadata['user_name'], 'B');
      expect(find.text('Hallo, B '), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await session.dispose();
    },
  );

  testWidgets('actual notification and private destinations reject guest', (
    tester,
  ) async {
    initialize();
    var requests = 0;
    api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://example.test/api'),
        session: session,
        clientFactory: () => MockClient((_) async {
          requests++;
          return http.Response('{}', 500);
        }),
      ),
    );
    for (final screen in <Widget>[
      NotifikasiScreen(api: api),
      OtpScreen(
        identifier: '',
        purpose: OtpPurpose.delete,
        method: 'wa',
        api: api,
      ),
    ]) {
      await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: screen));
      await tester.pumpAndSettle();
      expect(find.text('Login diperlukan'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    }
    expect(requests, 0);
    await tester.pumpWidget(const SizedBox());
    await session.dispose();
  });

  for (final purpose in [OtpPurpose.contact, OtpPurpose.delete]) {
    for (final succeeded in [false, true]) {
      testWidgets(
        'private OTP (${purpose.name}): ${succeeded ? 'success survives logout' : 'business 401 retains session'}',
        (tester) async {
          initialize();
          await session.saveIfCurrent('A', user: {'id': 1, 'name': 'A'});
          final cooldown = AuthCooldown();
          final contact = purpose == OtpPurpose.contact;
          const dummyPassword = 'synthetic test password';
          final endpoint = contact ? '/api/ubah-kontak' : '/api/hapus-akun';
          final requests = <http.Request>[];
          var probes = 0;
          api = ApiService(
            session: session,
            client: ApiClient(
              baseUrl: Uri.parse('https://example.test/api'),
              session: session,
              clientFactory: () => MockClient((request) async {
                requests.add(request);
                if (request.url.path == '$endpoint/send-otp') {
                  return http.Response('{}', 200);
                }
                if (succeeded) return http.Response('{}', 200);
                if (request.url.path.endsWith('/user')) {
                  probes++;
                  return http.Response('{"id":1,"name":"A"}', 200);
                }
                return http.Response('{"message":"OTP salah"}', 401);
              }),
            ),
          );
          await tester.pumpWidget(
            MaterialApp(
              home: OtpScreen(
                identifier: contact ? '081234567890' : '',
                purpose: purpose,
                method: 'wa',
                api: api,
                cooldown: cooldown,
              ),
            ),
          );
          await tester.pumpAndSettle();
          if (contact) {
            final password = find.widgetWithText(TextField, 'Kata sandi akun');
            await tester.ensureVisible(password);
            await tester.enterText(password, dummyPassword);
          }
          final send = find.widgetWithText(OutlinedButton, 'Kirim OTP');
          await tester.ensureVisible(send);
          await tester.tap(send);
          await tester.pumpAndSettle();
          expect(requests.map((r) => r.url.path), ['$endpoint/send-otp']);
          expect(
            jsonDecode(requests.single.body),
            contact
                ? {
                    'method': 'wa',
                    'target_contact': '081234567890',
                    'old_password': dummyPassword,
                  }
                : {'method': 'wa'},
          );
          expect(cooldown.remaining('otp'), greaterThan(0));
          await tester.enterText(find.byType(TextFormField).last, '012345');
          final verify = find.widgetWithText(FilledButton, 'Verifikasi');
          await tester.ensureVisible(verify);
          expect(tester.widget<FilledButton>(verify).onPressed, isNotNull);
          await tester.tap(verify);
          await tester.pumpAndSettle();
          if (succeeded) {
            expect(session.hasSession, isFalse);
            expect(find.byType(OtpScreen), findsNothing);
            expect(
              find.text(
                contact
                    ? 'Nomor WhatsApp berhasil diubah. Silakan masuk kembali.'
                    : 'Akun berhasil dihapus.',
              ),
              findsOneWidget,
            );
            await tester.pumpWidget(const SizedBox());
            await session.dispose();
            return;
          }
          expect(requests.map((r) => '${r.method} ${r.url.path}'), [
            'POST $endpoint/send-otp',
            '${contact ? 'POST' : 'DELETE'} $endpoint',
            'GET /api/user',
          ]);
          expect(probes, 1);
          expect(session.hasSession, true);
          expect(session.metadata['user_name'], 'A');
          expect(
            find.text('Kode OTP salah, kedaluwarsa, atau sudah digunakan.'),
            findsOneWidget,
          );
          expect(find.byType(LoginScreen), findsNothing);
          await tester.pumpWidget(const SizedBox());
          await session.dispose();
        },
      );
    }
  }

  testWidgets('late profile response A cannot replace visible metadata B', (
    tester,
  ) async {
    initialize();
    await session.saveIfCurrent('A', user: {'id': 1, 'name': 'A'});
    final response = Completer<http.Response>();
    var sent = false;
    api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://example.test/api'),
        session: session,
        clientFactory: () => MockClient((_) {
          sent = true;
          return response.future;
        }),
      ),
    );
    final update = api.updateProfile('late A', '', null);
    await tester.pump();
    expect(sent, true);
    await session.clear();
    await session.saveIfCurrent('B', user: {'id': 2, 'name': 'B'});
    await tester.pumpWidget(
      MaterialApp(
        home: SessionBoundary(
          api: api,
          builder: (_) => Scaffold(body: Text(session.metadata['user_name']!)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    response.complete(
      http.Response('{"success":true,"data":{"id":1,"name":"late A"}}', 200),
    );
    await tester.pump();
    expect((await update).isSuccess, false);
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    expect(find.text('late A', skipOffstage: false), findsNothing);
    expect(find.byType(LoginScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await session.dispose();
  });
}
