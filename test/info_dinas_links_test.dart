import 'package:aquara_mobile/screens/info_dinas_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Inspect the launcher seam without adding a dependency.
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'services/fake_token_store.dart';

class _Launcher extends UrlLauncherPlatform {
  final urls = <String>[];
  Future<bool> Function() result = () async => true;

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    urls.add(url);
    return result();
  }
}

void main() {
  testWidgets('guest quick links retain their layout and open external URLs', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    SharedPreferences.setMockInitialValues({});
    final session = SessionService(store: FakeTokenStore());
    final api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://samudera.example.test/api'),
        session: session,
        clientFactory: () => MockClient((request) async {
          expect(request.url.path, '/api/visitor/posts');
          expect(request.headers['Authorization'], isNull);
          return http.Response('{"success":true,"data":[]}', 200);
        }),
      ),
    );
    final previous = UrlLauncherPlatform.instance;
    final launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    try {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: InfoDinasScreen(api: api),
        ),
      );
      await tester.pumpAndSettle();

      final dinas = find.text('Dinas Perikanan');
      final jabar = find.text('Pemprov Jabar');
      final kab = find.text('Kab. Indramayu');
      expect(tester.getTopLeft(dinas).dy, tester.getTopLeft(jabar).dy);
      expect(tester.getCenter(dinas).dx, lessThan(tester.getCenter(jabar).dx));
      expect(
        tester.getTopLeft(kab).dy,
        greaterThan(tester.getBottomLeft(dinas).dy),
      );
      expect(find.text('Belum ada berita terbaru'), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final button in [dinas, jabar, kab]) {
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }
      expect(launcher.urls, [
        'https://diskanla.indramayukab.go.id/',
        'https://jabarprov.go.id',
        'https://indramayukab.go.id/',
      ]);

      for (final failure in <Future<bool> Function()>[
        () async => false,
        () async => throw PlatformException(code: 'NO_BROWSER'),
      ]) {
        launcher.result = failure;
        await tester.tap(kab);
        await tester.pumpAndSettle();
        expect(find.text('Gagal membuka tautan di browser.'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
    } finally {
      UrlLauncherPlatform.instance = previous;
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      final closing = session.dispose();
      await tester.pump();
      await closing;
    }
  });
}
