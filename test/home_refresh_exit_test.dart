import 'dart:async';
import 'dart:convert';

import 'package:aquara_mobile/screens/home_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/samudera_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

const _fish = '/api/fish-types';
const _news = '/api/posts';
const _count = '/api/notifications/unread-count';
const _failure = 'Sebagian data Beranda gagal dimuat ulang.';
final _home = find.byKey(const Key('home-scroll'));
final _exitTitle = find.text('Keluar Aplikasi?');

http.Response _response(String path, String version) {
  final data = switch (path.replaceFirst('/api/visitor/', '/api/')) {
    _fish => {
      'status': 'success',
      'data': [
        {
          'id': 1,
          'name': 'Ikan $version',
          'fcr_ratio': '1.2',
          'harvest_duration_days': 90,
          'market_price_per_kg': '25000',
          'standard_density_per_m2': 100,
          'survival_rate': '90',
          'feed_price_per_kg': '12000',
        },
      ],
    },
    _news => {
      'success': true,
      'data': [
        {'id': 1, 'title': 'Berita $version', 'content': 'Isi berita'},
      ],
    },
    _count => {'success': true, 'unread_count': version == 'awal' ? 1 : 2},
    _ => {'success': true, 'data': []},
  };
  return http.Response(jsonEncode(data), 200);
}

void main() {
  late SessionService session;
  late FakeTokenStore store;
  late GlobalKey<NavigatorState> navigator;
  late List<http.Request> requests;
  late List<MethodCall> platformCalls;

  Future<void> mount(
    WidgetTester tester, {
    bool login = true,
    bool dark = false,
    double textScale = 1,
    Future<http.Response> Function(String path, int calls)? respond,
    ValueNotifier<double>? keyboardHeight,
  }) async {
    SharedPreferences.setMockInitialValues({});
    GoogleFonts.config.allowRuntimeFetching = false;
    store = FakeTokenStore();
    session = SessionService(store: store);
    if (login) {
      await session.saveIfCurrent(
        'synthetic',
        user: {'id': 1, 'name': 'Nelayan'},
      );
    }
    navigator = GlobalKey<NavigatorState>();
    requests = [];
    platformCalls = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call);
      return null;
    });
    final api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://example.test/api'),
        session: session,
        clientFactory: () => MockClient((request) async {
          requests.add(request);
          final path = request.url.path;
          final calls = requests.where((r) => r.url.path == path).length;
          return respond?.call(path, calls) ?? _response(path, 'awal');
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: samuderaTheme(dark ? Brightness.dark : Brightness.light),
        builder: (context, child) {
          Widget withInsets(double bottom) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              padding: const EdgeInsets.only(top: 24, bottom: 24),
              viewInsets: EdgeInsets.only(bottom: bottom),
            ),
            child: child!,
          );
          return keyboardHeight == null
              ? withInsets(0)
              : ValueListenableBuilder(
                  valueListenable: keyboardHeight,
                  builder: (_, bottom, _) => withInsets(bottom),
                );
        },
        home: HomeScreen(api: api),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      final disposing = session.dispose();
      await tester.pump();
      await disposing;
    });
  }

  Future<void> pull(WidgetTester tester) async {
    await tester.dragFrom(const Offset(180, 140), const Offset(0, 330));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
  }

  testWidgets(
    'refresh starts at top, joins repeat pulls and updates all data',
    (tester) async {
      final next = <String, Completer<http.Response>>{
        for (final path in [_fish, _news, _count]) path: Completer(),
      };
      await mount(
        tester,
        respond: (path, calls) async {
          return calls == 1 ? _response(path, 'awal') : next[path]!.future;
        },
      );
      final scroll = find
          .descendant(of: _home, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scroll).position;
      position.jumpTo(80);
      await tester.pump();
      await pull(tester);
      await tester.pumpAndSettle();
      expect(requests, hasLength(3));
      position.jumpTo(0);
      await tester.pump();

      await pull(tester);
      expect(requests, hasLength(6));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('Ikan awal'), findsOneWidget);
      expect(find.text('Berita awal'), findsOneWidget);
      await pull(tester);
      expect(requests, hasLength(6));
      for (final path in next.keys) {
        expect(requests.where((r) => r.url.path == path), hasLength(2));
        expect(
          requests
              .lastWhere((r) => r.url.path == path)
              .headers['authorization'],
          'Bearer synthetic',
        );
      }
      next[_fish]!.complete(_response(_fish, 'baru'));
      next[_count]!.complete(_response(_count, 'baru'));
      await tester.pump();
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      next[_news]!.complete(_response(_news, 'baru'));
      await tester.pumpAndSettle();
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Ikan baru'), findsOneWidget);
      expect(find.text('Berita baru'), findsOneWidget);
      expect(find.text('2'), findsWidgets);
    },
  );

  testWidgets('failed refresh preserves the last successful section only', (
    tester,
  ) async {
    await mount(
      tester,
      respond: (path, calls) async {
        if (calls == 1) return _response(path, 'awal');
        if (path == _news || path == _count) return http.Response('{}', 503);
        return _response(path, 'baru');
      },
    );
    await pull(tester);
    await tester.pumpAndSettle();
    expect(requests, hasLength(6));
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.text('Ikan baru'), findsOneWidget);
    expect(find.text('Berita awal'), findsOneWidget);
    expect(
      tester
          .widget<Badge>(
            find.descendant(
              of: find.byTooltip('Notifikasi'),
              matching: find.byType(Badge),
            ),
          )
          .label,
      isA<Text>().having((text) => text.data, 'count', '1'),
    );
    expect(find.text(_failure), findsOneWidget);
  });

  testWidgets('guest refresh never calls private endpoints', (tester) async {
    await mount(tester, login: false);
    await pull(tester);
    await tester.pumpAndSettle();
    expect(
      requests.map((r) => r.url.path),
      unorderedEquals([
        '/api/visitor/fish-types',
        '/api/visitor/posts',
        '/api/visitor/fish-types',
        '/api/visitor/posts',
      ]),
    );
    expect(
      requests.every(
        (r) => r.method == 'GET' && r.headers['Authorization'] == null,
      ),
      isTrue,
    );
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.text(_failure), findsNothing);
    expect(find.text('Berita awal'), findsWidgets);
  });

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Android Back closes details and modals, then returns tabs to Home',
    (tester) async {
      await mount(tester);
      final preview = find.byKey(const ValueKey('news-preview-1'));
      await tester.ensureVisible(preview);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(find.text('Isi berita'), findsOneWidget);
      await back(tester);
      expect(_home, findsOneWidget);
      expect(_exitTitle, findsNothing);

      unawaited(
        showDialog<void>(
          context: tester.element(_home),
          builder: (_) => const AlertDialog(title: Text('Modal lain')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Modal lain'), findsOneWidget);
      await back(tester);
      expect(find.text('Modal lain'), findsNothing);
      expect(_exitTitle, findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(BottomNavigationBar),
          matching: find.text('Berita'),
        ),
      );
      await tester.pumpAndSettle();
      expect(_home, findsNothing);
      await back(tester);
      expect(_home, findsOneWidget);
      expect(_exitTitle, findsNothing);
    },
  );

  testWidgets('Android Back with keyboard does not switch tabs or prompt', (
    tester,
  ) async {
    final keyboard = ValueNotifier(0.0);
    await mount(tester, login: false, keyboardHeight: keyboard);
    tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).onTap!(
      3,
    );
    await tester.pumpAndSettle();
    expect(_home, findsNothing);
    // The test simulates Android's IME insets independently of the tab UI.
    keyboard.value = 280;
    await tester.pumpAndSettle();
    await back(tester);
    expect(_home, findsNothing);
    expect(_exitTitle, findsNothing);
    keyboard.value = 0;
    await tester.pumpAndSettle();
    await back(tester);
    expect(_home, findsOneWidget);
  });

  testWidgets('exit panel at 320 dp and 2× text; dismissals keep session', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester, dark: true, textScale: 2);
    await back(tester);
    expect(_exitTitle, findsOneWidget);
    expect(find.text('Sampai jumpa kembali di SAMUDERA.'), findsOneWidget);
    final cancel = find.widgetWithText(TextButton, 'Batal');
    final confirm = find.widgetWithText(FilledButton, 'Ya, Keluar');
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    expect(cancel.hitTestable(), findsOneWidget);
    expect(confirm.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(_exitTitle, findsNothing);
    expect(_home, findsOneWidget);

    await back(tester);
    await tester.tapAt(const Offset(160, 8));
    await tester.pumpAndSettle();
    expect(_exitTitle, findsNothing);

    await back(tester);
    await back(tester);
    expect(_exitTitle, findsNothing);
    expect(
      platformCalls.where((c) => c.method == 'SystemNavigator.pop'),
      isEmpty,
    );

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('Keluar Aplikasi?', skipOffstage: false), findsOneWidget);
    await back(tester);
    expect(_exitTitle, findsNothing);
    await back(tester);
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(
      platformCalls.where((c) => c.method == 'SystemNavigator.pop'),
      hasLength(1),
    );
    expect(await store.read(), 'synthetic');
    expect(session.hasSession, isTrue);
  });
}
