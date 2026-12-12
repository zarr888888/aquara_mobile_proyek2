import 'dart:convert';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:aquara_mobile/screens/home_screen.dart';
import 'package:aquara_mobile/screens/asisten_samudera_screen.dart';
import 'package:aquara_mobile/screens/icon_credits_screen.dart';
import 'package:aquara_mobile/screens/analysis_screen.dart';
import 'package:aquara_mobile/screens/pasar_screen.dart';
import 'package:aquara_mobile/screens/catalog_screen.dart';
import 'package:aquara_mobile/screens/forum_screen.dart';
import 'package:aquara_mobile/screens/external_info_screen.dart';
import 'package:aquara_mobile/screens/pre_order_screen.dart';
import 'package:aquara_mobile/screens/pesanan_screen.dart';
import 'package:aquara_mobile/screens/retail_screen.dart';
import 'package:aquara_mobile/screens/ai_fisho_screen.dart';
import 'package:aquara_mobile/screens/berita_screen.dart';
import 'package:aquara_mobile/screens/info_dinas_screen.dart';
import 'package:aquara_mobile/screens/market_price_screen.dart';
import 'package:aquara_mobile/screens/consultation_screen.dart';
import 'package:aquara_mobile/screens/semua_komoditas_screen.dart';
import 'package:aquara_mobile/screens/notifikasi_screen.dart';
import 'package:aquara_mobile/screens/sos_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/home_services.dart';
import 'package:aquara_mobile/widgets/samudera_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';
import 'package:image_picker/image_picker.dart';
import 'package:aquara_mobile/services/sos_api.dart';

class _Routes extends NavigatorObserver {
  final pushed = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SessionService session;
  late ApiService api;
  late _Routes routes;
  final requests = <http.Request>[];

  Future<void> mount(
    WidgetTester tester, {
    bool login = true,
    bool dark = false,
    double scale = 1,
    Future<XFile?> Function(ImageSource)? picker,
    int unread = 0,
    bool appTheme = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    GoogleFonts.config.allowRuntimeFetching = false;
    session = SessionService(store: FakeTokenStore());
    await session.snapshot();
    if (login) {
      await session.saveIfCurrent(
        'synthetic',
        user: {'id': 1, 'name': 'Nelayan'},
      );
    }
    requests.clear();
    api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://example.test/api'),
        session: session,
        clientFactory: () => MockClient((r) async {
          requests.add(r);
          if (r.url.path.endsWith('/notifications/unread-count')) {
            return http.Response(
              jsonEncode({'success': true, 'unread_count': unread}),
              200,
            );
          }
          if (const [
            '/api/retail-orders',
            '/api/pre-order',
          ].contains(r.url.path)) {
            return http.Response(
              jsonEncode({
                'success': true,
                'data': {
                  'data': [],
                  'current_page': 1,
                  'last_page': 1,
                  'per_page': 20,
                  'total': 0,
                  'from': null,
                  'to': null,
                },
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'status': 'success', 'data': []}),
            200,
          );
        }),
      ),
    );
    routes = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [routes],
        theme: appTheme
            ? samuderaTheme(dark ? Brightness.dark : Brightness.light)
            : ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: const EdgeInsets.only(top: 24, bottom: 24),
          ),
          child: child!,
        ),
        home: HomeScreen(api: api, pickSosPhoto: picker),
      ),
    );
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      final closing = session.dispose();
      await tester.pump();
      await closing;
    });
  }

  Future<void> catalog(WidgetTester tester) async {
    tester.widget<InkWell>(find.byKey(const ValueKey('service-all'))).onTap!();
    await tester.pumpAndSettle();
  }

  for (final (width, scale, columns) in [
    (360.0, 1.0, 4),
    (412.0, 1.0, 4),
    (320.0, 2.0, 2),
    (1024.0, 1.0, 4),
  ]) {
    testWidgets('Home grids fit at $width dp / ${scale}x', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, login: false, scale: scale, appTheme: true);
      final grids = find.byType(ServiceGrid);
      expect(grids, findsNWidgets(2));
      final firstTileWidths = <double>[];
      for (var i = 0; i < 2; i++) {
        final grid = grids.at(i);
        final tiles = find.descendant(
          of: grid,
          matching: find.byType(ServiceTile),
        );
        final frames = find.descendant(
          of: grid,
          matching: find.byType(ServiceIconFrame),
        );
        final top = tester.getTopLeft(frames.first).dy;
        expect(tiles, findsNWidgets(i == 0 ? 4 : 8));
        expect(
          frames.evaluate().where(
            (element) =>
                tester.getTopLeft(find.byWidget(element.widget)).dy == top,
          ),
          hasLength(columns),
        );
        final frameSize = const Size.square(ServiceIconFrame.size);
        for (var j = 0; j < tiles.evaluate().length; j++) {
          final tile = tiles.at(j);
          final service = tester.widget<ServiceTile>(tile).service;
          final label = find.descendant(
            of: tile,
            matching: find.text(service.label),
          );
          expect(tester.getSize(frames.at(j)), frameSize);
          final richText = find.descendant(
            of: label,
            matching: find.byType(RichText),
          );
          final paragraph = tester.widget<RichText>(richText);
          final painter = TextPainter(
            text: paragraph.text,
            textScaler: paragraph.textScaler,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: tester.getSize(richText).width);
          expect(paragraph.textScaler.scale(12), 12 * scale);
          expect(
            tester.getSize(richText).height,
            greaterThanOrEqualTo(painter.height),
          );
          painter.dispose();
          await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
          await tester.pumpAndSettle();
          expect(tile.hitTestable(), findsOneWidget);
        }
        firstTileWidths.add(tester.getSize(tiles.first).width);
      }
      expect(firstTileWidths.first, firstTileWidths.last);
      if (width > 800) expect(firstTileWidths.first, lessThanOrEqualTo(100));
      expect(tester.takeException(), isNull);
    });
  }

  for (final login in [false, true]) {
    testWidgets('single Asisten entry login=$login; back preserves home', (
      tester,
    ) async {
      await mount(tester, login: login);
      final entry = find.byKey(const Key('home-asisten'));
      expect(entry, findsOneWidget);
      final rect = tester.getRect(entry);
      expect(rect.width, greaterThanOrEqualTo(48));
      expect(rect.height, greaterThanOrEqualTo(48));
      expect(
        rect.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(BottomNavigationBar)).top),
      );
      expect(
        rect.overlaps(tester.getRect(find.byKey(const Key('sos-camera')))),
        isFalse,
      );
      await tester.ensureVisible(entry);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      if (login) {
        expect(find.byType(AsistenSamuderaScreen), findsOneWidget);
        expect(find.text(asistenSimulationLabel), findsOneWidget);
        expect(
          requests.where((r) => r.url.path == '/api/asisten/chat').length,
          1,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(BottomNavigationBar), findsOneWidget);
        expect(find.byKey(const Key('support-playback')), findsOneWidget);
      } else {
        expect(find.byType(AsistenSamuderaScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(requests.where((r) => r.url.path.contains('asisten')), isEmpty);
      }
    });
  }

  testWidgets('support pause survives tab removal and return', (tester) async {
    await mount(tester);
    await tester.ensureVisible(find.byKey(const Key('support-playback')));
    await tester.pump();
    await tester.tap(find.text('Jeda'));
    await tester.pump();
    tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).onTap!(
      3,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 20));
    expect(find.byKey(const Key('home-asisten')), findsNothing);
    expect(find.byKey(const Key('support-banners')), findsNothing);
    tester.widget<BottomNavigationBar>(find.byType(BottomNavigationBar)).onTap!(
      0,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('home-asisten')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('support-playback')));
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('Lanjut'), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    await tester.tap(find.text('Lanjut'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('1 / 4'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 516));
    await tester.pump();
    expect(find.text('2 / 4'), findsOneWidget);
  });

  for (final login in [false, true]) {
    for (var index = 0; index < 4; index++) {
      testWidgets('restored support banner $index login=$login physical tap', (
        tester,
      ) async {
        await mount(tester, login: login);
        await tester.ensureVisible(find.byKey(const Key('support-banners')));
        await tester.pumpAndSettle();
        final target = find.byKey(ValueKey('support-banner-$index'));
        await tester.scrollUntilVisible(
          target,
          350,
          scrollable: find.descendant(
            of: find.byKey(const Key('support-banners')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
        final position = tester.getCenter(target);
        await tester.tapAt(position);
        await tester.tapAt(position);
        await tester.pumpAndSettle();
        final type = [
          AnalysisScreen,
          PasarScreen,
          ForumScreen,
          ConsultationScreen,
        ][index];
        expect(find.byType(type), findsOneWidget);
        expect(requests.every((r) => r.method == 'GET'), true);
        {
          if (index == 0 || index == 3) {
            await tester.tap(find.byIcon(Icons.arrow_back));
          } else {
            await tester.pageBack();
          }
          await tester.pumpAndSettle();
          expect(find.byType(HomeScreen), findsOneWidget);
          expect(find.text('Mendukung Pembudidaya'), findsOneWidget);
        }
      });
    }
  }

  for (final source in ImageSource.values) {
    testWidgets(
      'SOS $source prefill no POST, double tap, validation and removal',
      (tester) async {
        var picks = 0;
        ImageSource? pickedSource;
        final data = await rootBundle.load('assets/icons/whatsapp.png');
        final file = XFile.fromData(
          Uint8List.sublistView(data),
          name: 'photo.png',
        );
        await SosPhoto.read(file);
        await mount(
          tester,
          picker: (actual) async {
            picks++;
            pickedSource = actual;
            return file;
          },
        );
        final nav = tester.widget<BottomNavigationBar>(
          find.byType(BottomNavigationBar),
        );
        nav.onTap!(2);
        nav.onTap!(2);
        await tester.pumpAndSettle();
        expect(find.text('Ambil Foto'), findsOneWidget);
        await tester.tap(
          find.text(
            source == ImageSource.camera ? 'Ambil Foto' : 'Pilih dari Galeri',
          ),
        );
        await tester.pumpAndSettle();
        expect(picks, 1);
        expect(pickedSource, source);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(SosScreen), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is Image && w.semanticLabel == 'Preview foto laporan SOS',
          ),
          findsOneWidget,
        );
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await Scrollable.ensureVisible(
          tester.element(find.text('Kirim laporan')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kirim laporan'));
        await tester.pumpAndSettle();
        expect(requests.where((r) => r.method == 'POST'), isEmpty);
        await Scrollable.ensureVisible(
          tester.element(find.text('Hapus foto')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus foto'));
        await tester.pumpAndSettle();
        expect(find.text('Hapus foto'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final outcome in ['cancel', 'denied', 'error', 'invalid']) {
    testWidgets('SOS picker $outcome creates no form or upload', (
      tester,
    ) async {
      await mount(
        tester,
        picker: (_) async {
          if (outcome == 'cancel') return null;
          if (outcome == 'invalid') {
            return XFile.fromData(Uint8List.fromList([1, 2, 3]));
          }
          throw PlatformException(code: outcome);
        },
      );
      await tester.tap(find.byKey(const Key('sos-camera')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ambil Foto'));
      await tester.pumpAndSettle();
      expect(find.byType(SosScreen), findsNothing);
      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      if (outcome != 'cancel') {
        expect(
          find.textContaining('Foto tidak dapat dipilih.'),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('SOS guest never opens picker', (tester) async {
    var picks = 0;
    await mount(
      tester,
      login: false,
      picker: (_) async {
        picks++;
        return null;
      },
    );
    await tester.tap(find.byKey(const Key('sos-camera')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(picks, 0);
    expect(find.text('Login diperlukan'), findsOneWidget);
  });

  testWidgets('SOS old account picker result discarded after account change', (
    tester,
  ) async {
    final pending = Completer<XFile?>();
    await mount(tester, picker: (_) => pending.future);
    await tester.tap(find.byKey(const Key('sos-camera')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ambil Foto'));
    await tester.pumpAndSettle();
    await session.saveIfCurrent('B', user: {'id': 2, 'name': 'B'});
    await tester.pumpAndSettle();
    final bytes = await rootBundle.load('assets/icons/whatsapp.png');
    pending.complete(XFile.fromData(bytes.buffer.asUint8List()));
    await tester.pumpAndSettle();
    expect(find.byType(SosScreen), findsNothing);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
  });

  testWidgets(
    'ten local PNGs decode, have alpha, credits map to official sources',
    (tester) async {
      expect(iconCredits.length, 10);
      await tester.runAsync(() async {
        for (final credit in iconCredits) {
          final data = await rootBundle.load(credit.asset);
          expect(data.buffer.asUint8List().take(8), [
            137,
            80,
            78,
            71,
            13,
            10,
            26,
            10,
          ]);
          final codec = await ui.instantiateImageCodec(
            data.buffer.asUint8List(),
          );
          final frame = await codec.getNextFrame();
          expect(frame.image.width, 512);
          expect(frame.image.height, 512);
          final rgba = await frame.image.toByteData();
          expect(
            [
              for (var i = 3; i < rgba!.lengthInBytes; i += 4) rgba.getUint8(i),
            ].any((a) => a < 255),
            isTrue,
          );
          expect(Uri.parse(credit.url).host, 'www.flaticon.com');
          expect(credit.author, isNotEmpty);
          frame.image.dispose();
          codec.dispose();
        }
      });
    },
  );

  for (final dark in [false, true]) {
    for (final login in [false, true]) {
      testWidgets(
        '320px text 2x keyboard scroll catalog dark=$dark login=$login',
        (tester) async {
          tester.view.physicalSize = const Size(320, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          await mount(tester, login: login, dark: dark, scale: 2);
          expect(find.text('SAMUDERA'), findsOneWidget);
          expect(
            find.text(login ? 'Hallo, Nelayan ' : 'Hallo, Pengunjung'),
            findsOneWidget,
          );
          expect(find.text('Simulasi'), findsNothing);
          expect(find.text('Tanya\nGombyang'), findsOneWidget);
          await tester.ensureVisible(find.text('SOS Bahari / Lapor Darurat'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.text('Kredit ilustrasi'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(find.byKey(const Key('home-search')));
          await tester.tap(find.byKey(const Key('home-search')));
          await tester.pumpAndSettle();
          expect(find.byType(ServiceCatalogScreen), findsOneWidget);
          final all = tester
              .widget<ServiceCatalogScreen>(find.byType(ServiceCatalogScreen))
              .services;
          expect(all.map((s) => s.id).toSet().length, 17);
          expect(all.where((s) => s.badge == 'Simulasi'), isEmpty);
          expect(
            all
                .where((s) => s.group == ServiceGroup.primary)
                .map((s) => s.label),
            [
              'Analisa Usaha',
              'Pasar Produk',
              'Katalog Ikan',
              'Forum Komunitas',
            ],
          );
          final before = requests.length;
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.enterText(
            find.byKey(const Key('catalog-search')),
            '  DINAS  ',
          );
          await tester.pumpAndSettle();
          expect(find.text('Info Dinas'), findsOneWidget);
          // Category tags are searched too: Berita and Info Dinas share this category.
          expect(find.byType(ServiceTile), findsNWidgets(2));
          await tester.ensureVisible(find.text('Info Dinas'));
          expect(tester.takeException(), isNull);
          await tester.enterText(
            find.byKey(const Key('catalog-search')),
            'tidak ada layanan ini',
          );
          await tester.pumpAndSettle();
          expect(find.text('Layanan tidak ditemukan.'), findsOneWidget);
          expect(requests.length, before);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  final destinations = <String, Type>{
    'analysis': AnalysisScreen,
    'market': PasarScreen,
    'fish': CatalogScreen,
    'forum': ForumScreen,
    'external-info-kkp': ExternalInfoScreen,
    'external-info-cuaca': ExternalInfoScreen,
    'external-info-tpi': ExternalInfoScreen,
    'orders': PesananScreen,
    'photo': AiFishoScreen,
    'my-forum': ForumScreen,
    'news': BeritaScreen,
    'department': InfoDinasScreen,
    'prices': MarketPriceScreen,
    'consultation': ConsultationScreen,
    'commodities': SemuaKomoditasScreen,
    'sos': SosScreen,
  };
  for (final entry in destinations.entries) {
    testWidgets(
      'registry ${entry.key} preserves destination and rejects queued duplicate',
      (tester) async {
        await mount(tester);
        await catalog(tester);
        final service = tester
            .widget<ServiceCatalogScreen>(find.byType(ServiceCatalogScreen))
            .services
            .singleWhere((s) => s.id == entry.key);
        final before = routes.pushed.length;
        service.onTap();
        service.onTap();
        service.onTap();
        expect(routes.pushed.length, before + 1);
        final route = routes.pushed.last as MaterialPageRoute<void>;
        final page = route.builder(
          tester.element(find.byType(ServiceCatalogScreen)),
        );
        expect(page.runtimeType, entry.value);
        if (page is ForumScreen) expect(page.mine, entry.key == 'my-forum');
        // Route wiring test; destination services/guards are covered separately.
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  for (final login in [false, true]) {
    testWidgets('notification action uses existing destination login=$login', (
      tester,
    ) async {
      await mount(tester, login: login, unread: 12);
      if (!login) {
        expect(find.byTooltip('Notifikasi'), findsNothing);
        expect(find.byTooltip('Masuk'), findsOneWidget);
        expect(
          requests.where((r) => r.url.path.contains('/notifications')),
          isEmpty,
        );
        return;
      }
      final button = tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) =>
              widget is IconButton &&
              widget.tooltip ==
                  (login ? 'Notifikasi' : 'Notifikasi (login diperlukan)'),
        ),
      );
      final badge = button.icon as Badge;
      expect(badge.isLabelVisible, login);
      if (!login) {
        expect(button.onPressed, isNull);
        expect(
          requests.where((r) => r.url.path.contains('/notifications')),
          isEmpty,
        );
        expect(routes.pushed, hasLength(1));
        return;
      }
      expect((badge.label as Text).data, '9+');
      button.onPressed!();
      button.onPressed!();
      expect(routes.pushed.length, 2);
      final route = routes.pushed.last as MaterialPageRoute<void>;
      expect(
        route.builder(tester.element(find.byType(HomeScreen))).runtimeType,
        NotifikasiScreen,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('both catalog entries share registry and guard', (tester) async {
    await mount(tester);
    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Lihat semua'),
    );
    final tile = tester.widget<InkWell>(
      find.byKey(const ValueKey('service-all')),
    );
    button.onPressed!();
    tile.onTap!();
    button.onPressed!();
    expect(routes.pushed.length, 2);
    await tester.pumpAndSettle();
    expect(find.byType(ServiceCatalogScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both catalog entry taps show secondary icon frames', (
    tester,
  ) async {
    await mount(tester, login: false);
    for (final entry in [
      find.text('Lihat semua'),
      find.byKey(const ValueKey('service-all')),
    ]) {
      await Scrollable.ensureVisible(tester.element(entry), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byType(ServiceCatalogScreen), findsOneWidget);
      final frames = tester.widgetList<ServiceIconFrame>(
        find.byType(ServiceIconFrame),
      );
      expect(frames, hasLength(17));
      expect(frames.every((frame) => !frame.usePastel), isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  for (final fromMarket in [false, true]) {
    testWidgets(
      'Pesanan choices and back stack from ${fromMarket ? 'Pasar' : 'Beranda'}',
      (tester) async {
        await mount(tester);
        final entry = find.byKey(
          ValueKey(fromMarket ? 'service-market' : 'service-orders'),
        );
        await tester.ensureVisible(entry);
        await tester.pumpAndSettle();
        if (!fromMarket) {
          expect(
            find.descendant(of: entry, matching: find.text('Pesanan')),
            findsOneWidget,
          );
        }
        await tester.tap(entry);
        await tester.pumpAndSettle();
        if (fromMarket) {
          final button = find.byTooltip('Pesanan');
          expect(
            find.descendant(
              of: button,
              matching: find.byIcon(Icons.receipt_long),
            ),
            findsOneWidget,
          );
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        expect(find.byType(PesananScreen), findsOneWidget);
        expect(find.widgetWithText(AppBar, 'Pesanan'), findsOneWidget);
        expect(
          requests.where(
            (r) =>
                ['/api/pre-order', '/api/retail-orders'].contains(r.url.path),
          ),
          isEmpty,
        );

        await tester.tap(find.text('Pesanan Grosir'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<PreOrderScreen>(find.byType(PreOrderScreen)).view,
          PreOrderView.history,
        );
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(PesananScreen), findsOneWidget);
        await tester.tap(find.text('Pesanan Eceran'));
        await tester.pumpAndSettle();
        final retail = tester.widget<RetailScreen>(find.byType(RetailScreen));
        expect(retail.orderId, isNull);
        expect(retail.product, isNull);
        final reads = requests.where(
          (r) => ['/api/pre-order', '/api/retail-orders'].contains(r.url.path),
        );
        expect(reads.map((r) => '${r.method} ${r.url.path}'), [
          'GET /api/pre-order',
          'GET /api/retail-orders',
        ]);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(PesananScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.byType(fromMarket ? PasarScreen : HomeScreen),
          findsOneWidget,
        );
        expect(find.byType(PesananScreen), findsNothing);
      },
    );
  }

  testWidgets('Pesanan shortcut opens public menu and gates order history', (
    tester,
  ) async {
    await mount(tester, login: false);
    final entry = find.byKey(const ValueKey('service-orders'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(PesananScreen), findsOneWidget);
    await tester.tap(find.text('Pesanan Grosir'));
    await tester.pumpAndSettle();
    expect(find.text('Login diperlukan'), findsOneWidget);
    expect(
      requests.where(
        (r) => ['/api/pre-order', '/api/retail-orders'].contains(r.url.path),
      ),
      isEmpty,
    );
  });
}
