import 'dart:convert';

import 'package:aquara_mobile/screens/analysis_screen.dart';
import 'package:aquara_mobile/screens/asisten_samudera_screen.dart';
import 'package:aquara_mobile/screens/home_screen.dart';
import 'package:aquara_mobile/screens/login_screen.dart';
import 'package:aquara_mobile/screens/pesanan_screen.dart';
import 'package:aquara_mobile/screens/splash_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

void main() {
  late ApiService api;
  late SessionService session;
  late List<http.Request> requests;
  Future<void> configure({bool simulated = false}) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({'showOnboarding': false});
    session = SessionService(store: FakeTokenStore());
    await session.snapshot();
    requests = [];
    api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://example.test/api'),
        session: session,
        clientFactory: () => MockClient((request) async {
          requests.add(request);
          final path = request.url.path;
          final Object body;
          if (path == '/api/login') {
            body = {
              'success': true,
              'token': 'fixture-token',
              'data': {'id': 9, 'name': 'Akun Uji'},
            };
          } else if (path.endsWith('fish-types')) {
            body = {
              'status': 'success',
              'data': [
                {
                  'id': 1,
                  'name': 'Nila Uji',
                  'fcr_ratio': 1.2,
                  'harvest_duration_days': 90,
                  'market_price_per_kg': 23000,
                  'standard_density_per_m2': 80,
                  'survival_rate': 90,
                  'feed_price_per_kg': 12000,
                },
              ],
            };
          } else if (path.endsWith('asisten/chat')) {
            body = {
              'success': true,
              'data': {
                'message': 'Cuaca uji',
                'reply':
                    jsonDecode(request.body)['message'] == 'Cuaca uji' ||
                        simulated
                    ? 'Jawaban uji'
                    : 'Jawaban saran uji',
                'is_mock': simulated,
                'created_at': '2026-12-07T00:00:00Z',
              },
            };
          } else {
            body = {'success': true, 'data': []};
          }
          return http.Response(jsonEncode(body), 200);
        }),
      ),
    );
  }

  testWidgets('Beranda pengunjung: Masuk, Profil, SOS tab dan pencarian', (
    tester,
  ) async {
    await configure();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: SplashScreen(api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hallo, Pengunjung'), findsOneWidget);
    expect(find.byTooltip('Notifikasi'), findsNothing);
    expect(find.byTooltip('Profil saya'), findsNothing);
    await tester.tap(find.byTooltip('Masuk'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Login diperlukan'), findsOneWidget);
    await tester.tap(find.text('Tidak, Lanjut Akses Pengunjung'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Login diperlukan'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'SOS');
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS Bahari'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya, Lanjut Login'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('SOS Bahari'), findsOneWidget);
    expect(
      requests.every(
        (r) =>
            r.url.path.startsWith('/api/visitor/') &&
            !r.headers.containsKey('authorization'),
      ),
      isTrue,
    );
  });

  testWidgets(
    'kalkulator pengunjung tidak memberi fokus atau membuka keyboard',
    (tester) async {
      await configure();
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: AnalysisScreen(api: api, autoFishName: 'Nila Uji'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nila Uji'), findsOneWidget);
      final input = find.widgetWithText(TextField, 'Luas Kolam');
      await tester.ensureVisible(input);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(find.text('Login diperlukan'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.text('Tidak, Lanjut Akses Pengunjung'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('HITUNG ANALISA'));
      await tester.tap(find.text('HITUNG ANALISA'));
      await tester.pumpAndSettle();
      expect(find.text('Login diperlukan'), findsOneWidget);
    },
  );

  testWidgets('menu pesanan publik tidak meminta riwayat sebelum login', (
    tester,
  ) async {
    await configure();
    await tester.pumpWidget(MaterialApp(home: PesananScreen(api: api)));
    await tester.pumpAndSettle();
    for (final title in ['Pesanan Grosir', 'Pesanan Eceran']) {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text('Login diperlukan'), findsOneWidget);
      await tester.tap(find.text('Tidak, Lanjut Akses Pengunjung'));
      await tester.pumpAndSettle();
    }
    expect(requests, isEmpty);
  });

  testWidgets('chat pengunjung dapat bertanya tanpa membaca riwayat', (
    tester,
  ) async {
    await configure();
    await tester.pumpWidget(MaterialApp(home: AsistenSamuderaScreen(api: api)));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await tester.enterText(find.byType(TextField), 'Cuaca uji');
    await tester.tap(find.byTooltip('Kirim pesan'));
    await tester.pumpAndSettle();
    expect(find.text('Jawaban uji'), findsOneWidget);
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/api/visitor/asisten/chat');
    expect(requests.single.headers['authorization'], isNull);
    await tester.tap(find.text('Gombyang bisa bantu apa?'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(jsonDecode(requests.last.body), {
      'message': 'Gombyang bisa bantu apa?',
    });
    expect(requests.last.headers['authorization'], isNull);
    await tester.scrollUntilVisible(
      find.text('Jawaban saran uji'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Jawaban saran uji'), findsOneWidget);
    expect(find.text('Gombyang • AI'), findsWidgets);
  });

  testWidgets('tamu tidak menampilkan simulasi dari backend lama', (
    tester,
  ) async {
    await configure(simulated: true);
    await tester.pumpWidget(MaterialApp(home: AsistenSamuderaScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gombyang bisa bantu apa?'));
    await tester.pumpAndSettle();
    expect(
      find.text('Asisten sedang tidak tersedia. Coba lagi nanti.'),
      findsOneWidget,
    );
    expect(find.text('Jawaban uji'), findsNothing);
    expect(requests, hasLength(1));
  });

  for (final fromDialog in [false, true]) {
    testWidgets(
      'jelajah dari ${fromDialog ? 'dialog' : 'ikon'} memakai Beranda yang sama',
      (tester) async {
        await configure();
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: HomeScreen(api: api),
          ),
        );
        await tester.pumpAndSettle();
        final original = tester.element(find.byType(HomeScreen));
        if (fromDialog) {
          await tester.tap(
            find.descendant(
              of: find.byType(BottomNavigationBar),
              matching: find.text('Berita'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('SOS'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Ya, Lanjut Login'));
        } else {
          await tester.tap(find.byTooltip('Masuk'));
        }
        await tester.pumpAndSettle();
        final explore = find.text('Jelajahi Layanan Pengunjung');
        await tester.ensureVisible(explore);
        await tester.tap(explore);
        await tester.pumpAndSettle();
        expect(find.text('Hallo, Pengunjung'), findsOneWidget);
        expect(tester.element(find.byType(HomeScreen)), same(original));
        expect(find.byType(LoginScreen, skipOffstage: false), findsNothing);
        expect(Navigator.of(original).canPop(), isFalse);
        expect(
          requests.every(
            (r) => r.method == 'GET' && !r.headers.containsKey('authorization'),
          ),
          isTrue,
        );
        await tester.tap(find.text('SOS'));
        await tester.pumpAndSettle();
        expect(find.text('Login diperlukan'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'login dari Pesanan kembali tanpa membuka riwayat; sesi berakhir',
    (tester) async {
      await configure();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: PesananScreen(api: api),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pesanan Grosir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya, Lanjut Login'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'uji@example.test',
      );
      await tester.enterText(find.byType(TextFormField).last, 'Fixture123');
      final submit = find.widgetWithText(FilledButton, 'Masuk');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(session.hasSession, isTrue);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.text('Pesanan Grosir'), findsOneWidget);
      expect(requests.map((r) => r.url.path), ['/api/login']);

      await session.invalidate(await session.snapshot());
      await tester.pumpAndSettle();
      expect(find.text('Hallo, Pengunjung'), findsOneWidget);
      expect(find.byType(PesananScreen, skipOffstage: false), findsNothing);
      expect(session.metadata, isEmpty);
    },
  );
}
