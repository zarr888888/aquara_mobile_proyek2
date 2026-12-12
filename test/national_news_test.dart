import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquara_mobile/screens/berita_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Inspect launch mode via the platform seam bundled with url_launcher.
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'services/fake_token_store.dart';

class _Launcher extends UrlLauncherPlatform {
  final opened = <String>[];

  @override
  Null get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    opened.add(url);
    return true;
  }
}

class _PhotoClient extends Fake implements HttpClient {
  final response = Completer<HttpClientResponse>();

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _PhotoRequest(response.future);
}

class _PhotoRequest extends Fake implements HttpClientRequest {
  _PhotoRequest(this.response);
  final Future<HttpClientResponse> response;
  @override
  Future<HttpClientResponse> close() => response;
}

class _PhotoResponse extends Stream<List<int>> implements HttpClientResponse {
  _PhotoResponse(this.statusCode, this.bytes);
  @override
  final int statusCode;
  final List<int> bytes;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(bytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const stamp = '2026-12-01T02:00:00Z';
  const publisher = 'https://news.example.test/artikel/1';
  const google = 'https://news.google.com/rss/articles/example';
  final fallback = find.byKey(const Key('national-news-image-fallback'));
  late SessionService session;
  late ApiService api;
  late http.Response response;
  late _Launcher launcher;
  final requests = <http.Request>[];

  http.Response snapshot({
    String? url = publisher,
    String? image,
    bool stale = false,
  }) => http.Response(
    jsonEncode({
      'success': true,
      'data': [
        if (url != null)
          {
            'title': 'Berita budidaya contoh',
            'publisher': 'Redaksi Contoh',
            'published_at': stamp,
            'article_url': url,
            'image_url': image,
          },
      ],
      'meta': {'last_synced_at': url == null ? null : stamp, 'is_stale': stale},
    }),
    200,
  );

  Future<void> initialize(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    session = SessionService(store: FakeTokenStore());
    await session.snapshot();
    requests.clear();
    response = snapshot();
    final previous = UrlLauncherPlatform.instance;
    launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    addTearDown(() async {
      UrlLauncherPlatform.instance = previous;
      await tester.pumpWidget(const SizedBox());
      final closing = session.dispose();
      await tester.pump();
      await closing;
    });
    api = ApiService(
      session: session,
      client: ApiClient(
        baseUrl: Uri.parse('https://samudera.example.test/api'),
        session: session,
        clientFactory: () => MockClient((request) async {
          if (request.url.path == '/api/visitor/posts' ||
              request.url.path == '/api/posts') {
            if (request.url.path == '/api/visitor/posts') {
              expect(request.headers['Authorization'], isNull);
            } else {
              requests.add(request);
            }
            return http.Response(
              '{"success":true,"data":[{"id":1,"title":"Berita Diskanla contoh","content":"Isi","image":null}]}',
              200,
            );
          }
          requests.add(request);
          expect(
            request.url.toString(),
            'https://samudera.example.test/api/info/national-news',
          );
          expect(request.headers.containsKey('Authorization'), false);
          return response;
        }),
      ),
    );
  }

  void newsTest(String name, Future<void> Function(WidgetTester) test) {
    testWidgets(name, (tester) async {
      await initialize(tester);
      await test(tester);
    });
  }

  Future<void> openTab(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: BeritaScreen(api: api)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(TabBarView), const Offset(-270, 0));
    await tester.pumpAndSettle();
  }

  newsTest('guest opens publisher and refresh failure retains stamped cards', (
    tester,
  ) async {
    await openTab(tester);
    expect(find.text('Redaksi Contoh'), findsOneWidget);
    expect(fallback, findsOneWidget);
    expect(requests, hasLength(1));
    await tester.tap(find.text('Buka Sumber >>'));
    expect(launcher.opened, [publisher]);
    for (final failure in [
      http.Response('{}', 503),
      snapshot(url: 'http://bad.test/article'),
    ]) {
      response = failure;
      await tester.tap(find.text('Muat ulang'));
      await tester.pumpAndSettle();
      expect(find.text('Berita budidaya contoh'), findsOneWidget);
      expect(
        find.textContaining('Menampilkan berita terakhir\nSinkronisasi:'),
        findsOneWidget,
      );
    }
    expect(requests, hasLength(3));
  });

  newsTest('empty shows official KKP and reload can show stale Google News', (
    tester,
  ) async {
    response = snapshot(url: null);
    await openTab(tester);
    expect(find.text('Belum ada berita tersimpan.'), findsOneWidget);
    await tester.tap(find.text('Buka Berita Resmi KKP'));
    expect(launcher.opened.single, 'https://www.kkp.go.id/news.html');
    response = snapshot(url: google, stale: true);
    await tester.tap(find.text('Muat ulang'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Menampilkan berita terakhir'), findsOneWidget);
    await tester.tap(find.text('Buka di Google News'));
    expect(launcher.opened.last, google);
  });

  for (final status in [200, 404]) {
    newsTest(
      'fixture photo $status uses fallback while loading and on failure',
      (tester) async {
        final photo = _PhotoClient();
        final previous = debugNetworkImageHttpClientProvider;
        debugNetworkImageHttpClientProvider = () => photo;
        try {
          response = snapshot(image: 'https://cdn.example.test/$status.png');
          await openTab(tester);
          expect(fallback, findsOneWidget);
          final bytes = (await rootBundle.load(
            'assets/logo2.png',
          )).buffer.asUint8List();
          await tester.runAsync(() async {
            final provider = tester
                .widget<Image>(find.byType(Image).last)
                .image;
            final decoded = Completer<void>();
            final stream = provider.resolve(ImageConfiguration.empty);
            final listener = ImageStreamListener(
              (_, _) => decoded.complete(),
              onError: (_, _) => decoded.complete(),
            );
            stream.addListener(listener);
            photo.response.complete(_PhotoResponse(status, bytes));
            await decoded.future;
            stream.removeListener(listener);
          });
          await tester.pumpAndSettle();
          expect(fallback, status == 200 ? findsNothing : findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox());
          debugNetworkImageHttpClientProvider = previous;
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
        }
      },
    );
  }

  newsTest('signed-in Info Diskanla retains its original private list', (
    tester,
  ) async {
    await session.saveIfCurrent('fixture-token', user: {'id': 1, 'name': 'A'});
    await openTab(tester);
    await tester.drag(find.byType(TabBarView), const Offset(270, 0));
    await tester.pumpAndSettle();
    expect(find.text('Berita Diskanla contoh'), findsOneWidget);
    final posts = requests.singleWhere(
      (request) => request.url.path == '/api/posts',
    );
    expect(posts.headers['Authorization'], 'Bearer fixture-token');
  });
}
