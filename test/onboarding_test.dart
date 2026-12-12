import 'package:aquara_mobile/screens/home_screen.dart';
import 'package:aquara_mobile/screens/login_screen.dart';
import 'package:aquara_mobile/screens/onboarding_screen.dart';
import 'package:aquara_mobile/screens/splash_screen.dart';
import 'package:aquara_mobile/widgets/onboarding_gombyang.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dialogs = [
  'Halo, aku Gombyang! Aku akan menemanimu mengenal SAMUDERA, '
      'aplikasi layanan perikanan dan kelautan untuk masyarakat Indramayu.',
  'Mau cek prakiraan BMKG untuk Karangsong atau Eretan? Buka Cuaca '
      'Maritim. Kalau mencari tempat pelelangan ikan, buka Daftar TPI.',
  'Kalau bingung cara memakai fitur, buka Tanya Gombyang. Kalau ingin '
      'berkonsultasi dengan Dinas, buka Konsultasi → WhatsApp Penyuluh.',
  'Kamu bisa mulai menjelajahi Beranda sebagai tamu. Kalau ingin '
      'memakai fitur yang memerlukan akun, masuk dulu, ya!',
];

Finder get _mascot => find.descendant(
  of: find.byType(OnboardingGombyang),
  matching: find.byType(RepaintBoundary),
);

// Page changes and the indicator finish even while Gombyang keeps swimming.
Future<void> _finishPageTransition(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('four complete dialogs, Gombyang on each page, swipe both ways', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
    for (var i = 0; i < _dialogs.length; i++) {
      await _finishPageTransition(tester);
      expect(find.text(_dialogs[i]).hitTestable(), findsOneWidget);
      expect(_mascot.hitTestable(), findsOneWidget);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFF009FE3),
      );
      expect(
        tester
            .widgetList<OnboardingGombyang>(find.byType(OnboardingGombyang))
            .where((mascot) => mascot.active),
        hasLength(1),
      );
      expect(find.bySemanticsLabel('Halaman ${i + 1} dari 4'), findsOneWidget);
      if (i == 0) {
        await tester.tap(find.text('Lanjut'));
      } else if (i < 3) {
        await tester.drag(find.byType(PageView), const Offset(-500, 0));
      }
    }
    expect(find.text('Lewati'), findsNothing);
    expect(find.text('Jelajahi Beranda').hitTestable(), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(500, 0));
    await _finishPageTransition(tester);
    expect(find.text(_dialogs[2]).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'dialog is immediate and the mascot still swims after 8 seconds',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
      expect(find.text(_dialogs.first).hitTestable(), findsOneWidget);
      final initial = tester.getCenter(_mascot);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.getCenter(_mascot).dy, lessThan(initial.dy));
      await tester.pump(const Duration(seconds: 8));
      final later = tester.getCenter(_mascot);
      await tester.pump(const Duration(milliseconds: 280));
      expect((tester.getCenter(_mascot) - later).distance, greaterThan(2));
      expect(find.text(_dialogs.first).hitTestable(), findsOneWidget);
    },
  );

  testWidgets('background stops the ticker and foreground continues', (
    tester,
  ) async {
    final binding = tester.binding;
    Future<void> lifecycle(AppLifecycleState state) async {
      // Deliver the platform message so Flutter generates legal intermediate states.
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec().encodeMessage(state.toString()),
        null,
      );
    }

    addTearDown(() => lifecycle(AppLifecycleState.resumed));
    await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));
    await tester.pump(const Duration(seconds: 2));
    await lifecycle(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    final pose = tester.getCenter(_mascot);
    expect(binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 8));
    expect(tester.getCenter(_mascot), pose);
    await lifecycle(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(tester.getCenter(_mascot), isNot(pose));
  });

  testWidgets(
    '320 dp, 2× text and reduced motion: content scrolls, buttons stay reachable',
    (tester) async {
      tester.view.physicalSize = const Size(320, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
              padding: const EdgeInsets.only(top: 24, bottom: 24),
            ),
            child: child!,
          ),
          home: const OnboardingScreen(),
        ),
      );
      expect(find.text('Lewati').hitTestable(), findsOneWidget);
      for (var i = 0; i < _dialogs.length; i++) {
        final paragraph = find.text(_dialogs[i]);
        expect(paragraph, findsOneWidget);
        final viewport = tester.getRect(find.byType(PageView));
        final verticalScroll = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(verticalScroll).position;
        final offsetWithTopVisible =
            position.pixels + tester.getTopLeft(paragraph).dy - viewport.top;
        position.jumpTo(
          offsetWithTopVisible.clamp(0, position.maxScrollExtent),
        );
        await tester.pump();
        expect(
          tester.getTopLeft(paragraph).dy,
          greaterThanOrEqualTo(viewport.top - 1),
        );
        final offsetWithBottomVisible =
            position.pixels +
            tester.getBottomLeft(paragraph).dy -
            viewport.bottom;
        position.jumpTo(
          offsetWithBottomVisible.clamp(0, position.maxScrollExtent),
        );
        await tester.pump();
        expect(
          tester.getBottomLeft(paragraph).dy,
          lessThanOrEqualTo(viewport.bottom + 1),
        );
        final pose = tester.getCenter(_mascot);
        await tester.pumpAndSettle();
        expect(tester.getCenter(_mascot), pose);
        expect(tester.binding.transientCallbackCount, 0);
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();
        final mascotBounds = tester.getRect(_mascot);
        expect(mascotBounds.top, greaterThanOrEqualTo(viewport.top));
        expect(mascotBounds.bottom, lessThan(viewport.bottom));
        final button = find.text(i == 3 ? 'Jelajahi Beranda' : 'Lanjut');
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getBottomRight(button).dy, lessThan(476));
        if (i < 3) {
          await tester.tap(button);
          await tester.pump();
        }
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('clean Splash → Lewati → guest Home; relaunch does not onboard', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = await SharedPreferences.getInstance();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SplashScreen()),
    );
    await tester.pump(const Duration(seconds: 3));
    await _finishPageTransition(tester);
    expect(find.byType(OnboardingScreen), findsOneWidget);

    await tester.tap(find.text('Lewati'));
    await _finishPageTransition(tester);
    expect(find.text(_dialogs.last).hitTestable(), findsOneWidget);
    expect(prefs.getBool('showOnboarding'), isNull);
    await tester.tap(find.text('Jelajahi Beranda'));
    // Home has its own continuing animations; advance the route, not all tickers.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(prefs.getBool('showOnboarding'), isFalse);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(find.byType(OnboardingScreen, skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(const MaterialApp(home: SplashScreen()));
    await tester.pump(const Duration(seconds: 3));
    await _finishPageTransition(tester);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(OnboardingScreen, skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
