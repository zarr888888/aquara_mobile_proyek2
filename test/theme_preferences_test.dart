import 'package:aquara_mobile/main.dart' as app;
import 'package:aquara_mobile/screens/pengaturan_screen.dart';
import 'package:aquara_mobile/screens/splash_screen.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/samudera_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services/fake_token_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    themeNotifier.value = ThemeMode.light;
  });

  test(
    'restores default, saved dark after session cleanup, and saved light',
    () async {
      themeNotifier.value = ThemeMode.dark;
      await restoreSamuderaTheme();
      expect(themeNotifier.value, ThemeMode.light);

      expect(await setSamuderaDarkMode(true), isTrue);
      final session = SessionService(store: FakeTokenStore());
      addTearDown(session.dispose);
      await session.saveIfCurrent(
        'synthetic',
        user: {'id': 1, 'name': 'Nelayan'},
      );
      await session.clear();
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(prefs.getBool(samuderaDarkModePreference), isTrue);
      themeNotifier.value = ThemeMode.light;
      await restoreSamuderaTheme();
      expect(themeNotifier.value, ThemeMode.dark);

      expect(await setSamuderaDarkMode(false), isTrue);
      await prefs.reload();
      expect(prefs.getBool(samuderaDarkModePreference), isFalse);
      themeNotifier.value = ThemeMode.dark;
      await restoreSamuderaTheme();
      expect(themeNotifier.value, ThemeMode.light);
    },
  );

  testWidgets(
    'startup restores theme and the settings switch preserves route and session',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'showOnboarding': false,
        samuderaDarkModePreference: true,
      });
      await app.main();
      await tester.pump();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Hallo, Pengunjung'), findsOneWidget);

      final session = SessionService.instance;
      await session.saveIfCurrent(
        'synthetic',
        user: {'id': 1, 'name': 'Nelayan'},
      );
      final before = await session.snapshot();
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final route = MaterialPageRoute<void>(
        builder: (_) => const PengaturanScreen(),
      );
      navigator.push(route);
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('settings-dark-mode'));
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      for (final mode in [ThemeMode.light, ThemeMode.dark, ThemeMode.light]) {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        final context = tester.element(toggle);
        final dark = mode == ThemeMode.dark;
        expect(
          Theme.of(context).brightness,
          dark ? Brightness.dark : Brightness.light,
        );
        expect(tester.widget<SwitchListTile>(toggle).value, dark);
        expect(ModalRoute.of(context), same(route));
        expect(Navigator.of(context), same(navigator));
        expect(session.owns(before), isTrue);
        expect(find.byType(SplashScreen), findsNothing);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(samuderaDarkModePreference), dark);
      }
      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Hallo, Nelayan '), findsOneWidget);
      expect(session.owns(before), isTrue);
      await tester.pumpWidget(const SizedBox());
      await session.clear();
      expect(tester.takeException(), isNull);
    },
  );
}
