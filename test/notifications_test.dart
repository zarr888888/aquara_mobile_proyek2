import 'dart:async';
import 'dart:convert';
import 'package:aquara_mobile/screens/forum_comments_screen.dart';
import 'package:aquara_mobile/screens/forum_screen.dart';
import 'package:aquara_mobile/screens/notifikasi_screen.dart';
import 'package:aquara_mobile/screens/login_screen.dart';
import 'package:aquara_mobile/screens/pasar_screen.dart';
import 'package:aquara_mobile/services/api_client.dart';
import 'package:aquara_mobile/services/api_result.dart';
import 'package:aquara_mobile/services/api_service.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:aquara_mobile/widgets/forum_post_card.dart';
import 'package:aquara_mobile/widgets/profile_identity.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/fake_token_store.dart';
import 'services/home_recovery_fixture.dart';
import 'forum_test.dart' as forum;

Map<String, Object?> item({
  Object? read = false,
  String type = 'unknown',
  int id = 1,
}) => {
  'id': id,
  'title': 'Notice $id',
  'message': 'Plain message',
  'type': type,
  'is_read': read,
  'reference_id': null,
  'user_id': null,
  'created_at': '2026-09-29T08:00:00Z',
};
http.Response listing(List<Object?> items, {int? count, bool more = false}) =>
    http.Response(
      jsonEncode({
        'success': true,
        'data': items,
        'has_more': more,
        'unread_count':
            count ??
            items
                .where(
                  (row) =>
                      row is Map &&
                      row['type'] != 'ai' &&
                      row['is_read'] == false,
                )
                .length,
      }),
      200,
    );

http.Response marked([int count = 0]) =>
    http.Response(jsonEncode({'success': true, 'unread_count': count}), 200);

void main() {
  late SessionService session;
  late ApiService api;
  late Future<http.Response> Function(http.Request) handler;
  final requests = <http.Request>[];
  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    requests.clear();
    handler = (_) async => listing([]);
  });
  Future<void> loginA() async {
    session = SessionService(store: FakeTokenStore());
    api = ApiService(
      session: session,
      client: ApiClient(
        session: session,
        baseUrl: Uri.parse('https://example.test/api'),
        clientFactory: () => MockClient((r) {
          final home = r.url.path.startsWith('/api/visitor/')
              ? homeRecoveryResponse(r)
              : null;
          if (home != null) return Future.value(home);
          requests.add(r);
          return handler(r);
        }),
      ),
    );
    await session.saveIfCurrent('A', user: {'id': 1, 'name': 'A'});
  }

  Future<void> mount(WidgetTester tester) async {
    await loginA();
    await tester.pumpWidget(MaterialApp(home: NotifikasiScreen(api: api)));
    await tester.pumpAndSettle();
  }

  for (final retail in [true, false]) {
    testWidgets(
      'seller inbox opens the exact ${retail ? 'retail' : 'wholesale'} order',
      (tester) async {
        final type = retail ? 'pesanan_eceran' : 'pesanan_grosir';
        final path = retail ? '/api/retail-orders/41' : '/api/pre-order/42';
        final id = retail ? 41 : 42;
        handler = (r) async {
          if (r.url.path.endsWith('/read')) return marked();
          if (r.url.path != path) {
            return listing([
              {...item(type: type), 'reference_id': id},
            ]);
          }
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {
                'id': id,
                'pasar_id': 70,
                'product_name': 'Bandeng expo',
                'status_bayar': 'Belum Bayar',
                'buyer_name': 'Pembeli uji',
                'seller_name': 'Penjual uji',
                'buyer': {'name': 'Pembeli uji'},
                if (retail) ...{
                  'buyer_id': 2,
                  'seller_id': 1,
                  'nama_ikan': 'Bandeng expo',
                  'jumlah': '2.000',
                  'satuan_jual': 'kg',
                  'harga_satuan': 12000,
                  'total_harga': 24000,
                } else ...{
                  'user_id': 2,
                  'total_tonase': '1.00',
                  'tgl_pengambilan': '2026-12-10',
                },
              },
            }),
            200,
          );
        };
        await mount(tester);
        await tester.tap(find.text('Notice 1'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lihat Pesanan'));
        await tester.pumpAndSettle();
        expect(
          requests.any(
            (r) => r.method == 'POST' && r.url.path.endsWith('/1/read'),
          ),
          isTrue,
        );
        expect(
          requests.where((r) => r.method == 'GET' && r.url.path == path),
          hasLength(1),
        );
        expect(find.text('Pembeli: Pembeli uji'), findsOneWidget);
        expect(find.text('Cetak Struk/Nota'), findsOneWidget);
        expect(find.text('Pembayaran di luar SAMUDERA'), findsNothing);
      },
    );
  }

  testWidgets('opens exact publication target and keeps unavailable messages', (
    tester,
  ) async {
    handler = (r) async => switch (r.url.path) {
      '/api/pasars/123' => http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'id': 123,
            'nama_ikan': 'Produk target 123',
            'harga': 12000,
            'deskripsi': 'Produk uji',
            'lokasi': 'TPI',
            'nomor_wa': '',
          },
        }),
        200,
      ),
      '/api/forum/234' => http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'id': 234,
            'user_id': '2',
            'author_name': 'Penulis',
            'content': 'Posting target 234',
            'likes_count': 0,
            'comments_count': 0,
            'root_comments_count': 0,
            'is_liked_by_me': false,
            'comments': [],
          },
        }),
        200,
      ),
      '/api/forum/404' => http.Response('{}', 404),
      _ => listing([
        {...item(read: true, id: 1, type: 'pasar'), 'reference_id': 123},
        {...item(read: true, id: 2, type: 'forum'), 'reference_id': 234},
        {...item(read: true, id: 3, type: 'forum'), 'reference_id': 404},
        item(id: 4, type: 'ai'),
      ]),
    };
    await mount(tester);
    expect(find.text('Notice 4'), findsNothing);
    await tester.tap(find.text('Notice 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cek Sekarang'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PasarScreen>(find.byType(PasarScreen)).product?['id'],
      123,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notice 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cek Sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('Posting target 234'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Detail Notifikasi'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notice 3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cek Sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('Konten tidak tersedia.'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    expect(requests.map((r) => r.url.path), [
      '/api/notifications',
      '/api/pasars/123',
      '/api/forum/234',
      '/api/forum/404',
    ]);
    expect(requests.every((r) => r.method == 'GET'), true);
  });

  testWidgets('same Forum card and actions from feed and notification', (
    tester,
  ) async {
    await loginA();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final shared = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      shared.add(call);
      return 'test';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var liked = false;
    var comments = 0;
    var removed = false;
    const image = 'https://images.example.test/forum.jpg';
    Map<String, dynamic> row() => {
      ...forum.post(id: 234, owner: 2),
      'user': {'id': 2, 'name': 'Penulis Forum'},
      'created_at': '2026-12-01T08:00:00Z',
      'image': image,
      'is_liked_by_me': liked,
      'likes_count': liked ? 8 : 7,
      'comments_count': comments,
      'root_comments_count': comments,
      'comments': [],
    };
    handler = (r) async => switch ((r.method, r.url.path)) {
      ('GET', '/api/notifications') => listing([
        {...item(read: true, type: 'forum'), 'reference_id': 234},
      ]),
      ('GET', '/api/forum') => forum.listing([row()]),
      ('GET', '/api/forum/234') =>
        removed
            ? http.Response('{}', 404)
            : http.Response(jsonEncode({'success': true, 'data': row()}), 200),
      ('GET', '/api/forum/234/comments') => forum.commentsListing([
        for (var i = 1; i <= comments; i++)
          forum.comment(id: i, postId: 234, content: 'Komentar uji $i'),
      ]),
      ('POST', '/api/forum/234/comment') => http.Response(
        jsonEncode({
          'success': true,
          'data': forum.comment(
            id: ++comments,
            postId: 234,
            content: (jsonDecode(r.body) as Map)['content'],
          ),
        }),
        200,
      ),
      ('POST', '/api/forum/234/toggle-like') =>
        removed
            ? http.Response('{}', 404)
            : http.Response(
                jsonEncode({
                  'success': true,
                  'status': (liked = !liked) ? 'liked' : 'unliked',
                }),
                200,
              ),
      _ => throw StateError('Unexpected request ${r.method} ${r.url.path}'),
    };
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => ForumScreen(api: api)),
                  ),
                  child: const Text('Buka feed'),
                ),
                TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => NotifikasiScreen(api: api),
                    ),
                  ),
                  child: const Text('Buka inbox'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    Rect? feedCard;
    for (final fromNotification in [false, true]) {
      await tap(find.text(fromNotification ? 'Buka inbox' : 'Buka feed'));
      final start = requests.length;
      if (fromNotification) {
        await tap(find.text('Notice 1'));
        await tap(find.text('Cek Sekarang'));
        expect(find.text('Posting Forum'), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsNothing);
      }
      final card = find.byType(ForumPostCard);
      expect(card, findsOneWidget);
      expect(find.byType(ProfileAvatar), findsOneWidget);
      expect(find.text('Penulis Forum'), findsOneWidget);
      expect(find.text('1/12/2026'), findsOneWidget);
      expect(find.text('Diskusi 234'), findsOneWidget);
      final photo = tester.widget<Image>(find.byType(Image));
      expect((photo.image as NetworkImage).url, image);
      expect(photo.height, 240);
      expect(photo.fit, BoxFit.contain);
      final rect = tester.getRect(card);
      if (fromNotification) {
        expect(rect, feedCard);
      } else {
        feedCard = rect;
      }
      expect(find.text('7 suka · $comments komentar'), findsOneWidget);
      await tap(find.byTooltip('Suka'));
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.text('8 suka · $comments komentar'), findsOneWidget);
      await tap(find.byTooltip('Suka'));
      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(find.text('7 suka · $comments komentar'), findsOneWidget);
      await tap(find.byTooltip('Bagikan'));
      expect(shared.last.method, 'share');
      expect(
        shared.last.arguments['text'],
        'Cek diskusi ini dari Penulis Forum:\n\nDiskusi 234',
      );
      await tap(find.byTooltip('Komentar'));
      expect(
        tester
            .widget<ForumCommentsScreen>(find.byType(ForumCommentsScreen))
            .postId,
        234,
      );
      final commentText = 'Komentar uji ${comments + 1}';
      await tester.enterText(find.byType(TextField), commentText);
      await tap(find.text('Kirim'));
      expect(find.text(commentText), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('7 suka · $comments komentar'), findsOneWidget);

      if (fromNotification) {
        expect(
          requests.skip(start).where((r) => r.url.path == '/api/forum'),
          isEmpty,
        );
        removed = true;
        await tap(find.byTooltip('Suka'));
        expect(find.text('Konten tidak tersedia.'), findsOneWidget);
        expect(card, findsNothing);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      if (fromNotification) {
        expect(find.text('Detail Notifikasi'), findsOneWidget);
        expect(find.text('Plain message'), findsOneWidget);
      }
    }
    expect(shared, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('server count and retry for read all, including unloaded pages', (
    tester,
  ) async {
    var count = 2;
    var failed = false;
    handler = (r) async {
      if (r.url.path.endsWith('/1/read')) return marked(--count);
      if (r.url.path.endsWith('/read-all')) {
        if (!failed) {
          failed = true;
          return http.Response('{}', 500);
        }
        count = 0;
        return marked();
      }
      return listing([item(read: count < 2)], count: count, more: true);
    };
    await loginA();
    final badge = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: NotifikasiScreen(api: api, onUnreadChanged: badge.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 notifikasi belum dibaca'), findsOneWidget);
    expect(requests.length, 1);
    await tester.tap(find.text('Notice 1'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1 notifikasi belum dibaca'), findsOneWidget);
    await tester.tap(find.text('Tandai semua sudah dibaca'));
    await tester.pumpAndSettle();
    expect(badge, [2, 1]);
    await tester.tap(find.text('Tandai semua sudah dibaca'));
    await tester.pumpAndSettle();
    expect(badge, [2, 1, 0]);
    expect(find.text('0 notifikasi belum dibaca'), findsOneWidget);
    expect(requests.where((r) => r.method == 'POST').map((r) => r.url.path), [
      '/api/notifications/1/read',
      '/api/notifications/read-all',
      '/api/notifications/read-all',
    ]);
  });

  Color? cardColor(WidgetTester tester) =>
      (tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: find.byKey(const ValueKey('notification-1')),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration)
          .color;

  testWidgets('moderation is plain text, reloads on resume and has no link', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const reason = 'Lele\n\nAlasan penghapusan: <b>Perbaiki deskripsi</b>';
    await mount(tester);
    expect(find.text('Belum ada notifikasi.'), findsOneWidget);
    handler = (request) async => request.method == 'POST'
        ? marked()
        : listing([
            {
              ...item(type: 'moderasi_pasar'),
              'title': 'Postingan Pasar Anda dihapus',
              'message': reason,
            },
          ]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Postingan Pasar Anda dihapus'), findsOneWidget);
    expect(find.text(reason), findsOneWidget);
    expect(find.textContaining('29 Sep 2026'), findsOneWidget);
    await tester.tap(find.text(reason));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      reason,
    );
    expect(find.text('Cek Sekarang'), findsNothing);
    expect(requests.map((r) => r.method), ['GET', 'GET', 'POST']);
    expect(tester.takeException(), isNull);
  });

  test(
    'endpoint contract, explicit bool/number normalization and backend order',
    () async {
      handler = (r) async => r.method == 'POST'
          ? http.Response('{"success":true}', 200)
          : listing([
              item(read: true, id: 4),
              item(read: false, id: 3),
              item(read: 1, id: 2),
              item(read: 0),
            ]);
      await loginA();
      final owner = await session.snapshot();
      final result = await api.fetchNotifications(expectedSession: owner);
      expect(result.data!.map((n) => n.id), [4, 3, 2, 1]);
      expect(result.data!.map((n) => n.isRead), [true, false, true, false]);
      expect(result.data!.first.referenceId, isNull);
      expect(
        (await api.markNotificationRead(1, expectedSession: owner)).isSuccess,
        true,
      );
      expect(requests.map((r) => r.method), ['GET', 'POST']);
      expect(requests.map((r) => r.url.path), [
        '/api/notifications',
        '/api/notifications/1/read',
      ]);
      for (final r in requests) {
        expect(r.url.origin, 'https://example.test');
        expect(r.url.hasQuery, false);
        expect(r.body, isEmpty);
        expect(r.headers['Authorization'], 'Bearer A');
        expect(r.headers['Accept'], 'application/json');
        expect(r.followRedirects, false);
      }
    },
  );

  test(
    'empty differs from malformed envelope, item, read value and mark response',
    () async {
      await loginA();
      final owner = await session.snapshot();
      expect(
        (await api.fetchNotifications(expectedSession: owner)).data,
        isEmpty,
      );
      for (final response in [
        http.Response('{}', 200),
        http.Response('broken', 200),
        listing([null]),
        listing([item(read: '1')]),
        listing([item(read: 2)]),
      ]) {
        handler = (_) async => response;
        final result = await api.fetchNotifications(expectedSession: owner);
        expect(result.failure!.kind, ApiErrorKind.invalidResponse);
        expect(result.data, isNull);
      }
      handler = (_) async => http.Response('{"success":false}', 200);
      expect(
        (await api.markNotificationRead(
          1,
          expectedSession: owner,
        )).failure!.kind,
        ApiErrorKind.invalidResponse,
      );
    },
  );

  for (final status in [401, 403, 404, 429]) {
    test('typed $status for both endpoints; only 401 clears session', () async {
      for (final mark in [false, true]) {
        await loginA();
        final owner = await session.snapshot();
        handler = (_) async => http.Response(
          '{"message":"private raw error"}',
          status,
          headers: {'retry-after': '3'},
        );
        final result = mark
            ? await api.markNotificationRead(1, expectedSession: owner)
            : await api.fetchNotifications(expectedSession: owner);
        expect(result.isSuccess, false);
        expect(result.statusCode, status);
        expect(result.failure!.message, isNot(contains('private raw error')));
        expect(session.hasSession, status != 401);
        if (status == 429) {
          expect(result.failure!.retryAfter, const Duration(seconds: 3));
        }
      }
    });
  }

  for (final mark in [false, true]) {
    test(
      'stale ${mark ? "mark" : "list"} never sends B token or clears B',
      () async {
        await loginA();
        final owner = await session.snapshot();
        final pending = Completer<http.Response>();
        final sent = Completer<void>();
        handler = (_) {
          sent.complete();
          return pending.future;
        };
        final operation = mark
            ? api.markNotificationRead(1, expectedSession: owner)
            : api.fetchNotifications(expectedSession: owner);
        await sent.future;
        await session.saveIfCurrent('B', user: {'id': 2, 'name': 'B'});
        pending.complete(http.Response('{}', 401));
        expect((await operation).failure!.kind, ApiErrorKind.staleSession);
        expect(session.metadata['user_name'], 'B');
        expect(await session.readToken(), 'B');
        final rejected = mark
            ? await api.markNotificationRead(1, expectedSession: owner)
            : await api.fetchNotifications(expectedSession: owner);
        expect(rejected.failure!.kind, ApiErrorKind.staleSession);
        expect(requests.length, 1);
        expect(requests.single.headers['Authorization'], 'Bearer A');
      },
    );
  }

  testWidgets('personal read succeeds and refresh reflects backend state', (
    tester,
  ) async {
    var read = false;
    handler = (r) async {
      if (r.method == 'POST') {
        read = true;
        return marked();
      }
      return listing([
        {...item(read: read), 'user_id': 1},
      ]);
    };
    await mount(tester);
    await tester.tap(find.text('Notice 1'));
    await tester.pumpAndSettle();
    expect(read, true);
    expect(find.text('Detail Notifikasi'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final readColor = cardColor(tester);
    expect(find.text('0 notifikasi belum dibaca'), findsOneWidget);
    await tester.tap(find.byTooltip('Muat ulang'));
    await tester.pumpAndSettle();
    expect(cardColor(tester), readColor);
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in [403, 404]) {
    testWidgets('$status retains unread and active screen', (tester) async {
      handler = (r) async =>
          r.method == 'GET' ? listing([item()]) : http.Response('{}', status);
      await mount(tester);
      final unread = cardColor(tester);
      await tester.tap(find.text('Notice 1'));
      await tester.pumpAndSettle();
      expect(cardColor(tester), unread);
      expect(
        find.text('Akses atau data notifikasi tidak tersedia.'),
        findsOneWidget,
      );
      expect(session.hasSession, true);
      expect(find.byType(LoginScreen), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final type in ['pasar', 'forum']) {
    testWidgets('$type null reference keeps detail without destination', (
      tester,
    ) async {
      handler = (r) async =>
          r.method == 'GET' ? listing([item(type: type)]) : marked();
      await mount(tester);
      await tester.tap(find.text('Notice 1'));
      await tester.pumpAndSettle();
      expect(find.text('Konten tidak tersedia.'), findsOneWidget);
      expect(find.text('Cek Sekarang'), findsNothing);
      expect(requests.where((r) => r.method == 'POST').length, 1);
      await session.clear();
      await tester.pumpAndSettle();
      expect(find.text('Hallo, Pengunjung'), findsOneWidget);
      expect(find.text('Notice 1', skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final dark in [false, true]) {
    testWidgets('320px large text empty/error/list dark=$dark', (tester) async {
      await loginA();
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: NotifikasiScreen(api: api),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Belum ada notifikasi.'), findsOneWidget);
      handler = (_) async => http.Response('invalid', 200);
      await tester.tap(find.byTooltip('Muat ulang'));
      await tester.pumpAndSettle();
      expect(find.text('Belum ada notifikasi.'), findsNothing);
      expect(find.textContaining('Format'), findsOneWidget);
      handler = (_) async => listing([
        {...item(), 'reference_id': 'https://evil.test', 'created_at': 'bad'},
      ]);
      await tester.tap(find.byTooltip('Muat ulang'));
      await tester.pumpAndSettle();
      expect(find.text('Tanggal tidak tersedia'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'global local read only after success; repeated taps deduplicated; refresh authoritative',
    (tester) async {
      final pending = Completer<http.Response>();
      handler = (r) async =>
          r.method == 'GET' ? listing([item()]) : pending.future;
      await mount(tester);
      final unread = cardColor(tester);
      await tester.tap(find.text('Notice 1'));
      await tester.tap(find.text('Notice 1'));
      await tester.pump();
      expect(requests.where((r) => r.method == 'POST').length, 1);
      expect(cardColor(tester), unread);
      pending.complete(marked());
      await tester.pumpAndSettle();
      expect(find.text('Detail Notifikasi'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(cardColor(tester), isNot(unread));
      await tester.tap(find.byTooltip('Muat ulang'));
      await tester.pumpAndSettle();
      expect(cardColor(tester), unread);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final header in [true, false]) {
    for (final mark in [true, false]) {
      testWidgets(
        '429 header=$header mark=$mark blocks refresh and taps, no auto retry',
        (tester) async {
          var limited = !mark;
          handler = (r) async {
            if (r.method == 'POST') limited = true;
            if (limited) {
              return http.Response(
                '{}',
                429,
                headers: header ? {'retry-after': '3'} : {},
              );
            }
            return listing([item()]);
          };
          await mount(tester);
          Color? unread;
          if (mark) {
            unread = cardColor(tester);
            await tester.tap(find.text('Notice 1'));
            await tester.pumpAndSettle();
            expect(cardColor(tester), unread);
            await tester.tap(find.text('Notice 1'));
          }
          expect(
            find.textContaining(
              header ? 'Tunggu 3 detik' : 'Jeda lokal 60 detik',
            ),
            findsOneWidget,
          );
          final count = requests.length;
          expect(
            tester.widget<IconButton>(find.byType(IconButton).last).onPressed,
            isNull,
          );
          await tester.pump(Duration(seconds: header ? 3 : 60));
          await tester.pump();
          expect(requests.length, count);
          expect(
            tester.widget<IconButton>(find.byType(IconButton).last).onPressed,
            isNotNull,
          );
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('401 leaves via boundary, removes private data and back stack', (
    tester,
  ) async {
    handler = (r) async =>
        r.method == 'GET' ? listing([item()]) : http.Response('{}', 401);
    await mount(tester);
    await tester.tap(find.text('Notice 1'));
    await tester.pumpAndSettle();
    expect(find.text('Hallo, Pengunjung'), findsOneWidget);
    expect(find.text('Notice 1', skipOffstage: false), findsNothing);
    expect(session.metadata, isEmpty);
    expect(
      Navigator.of(tester.element(find.text('Hallo, Pengunjung'))).canPop(),
      false,
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final mark in [false, true]) {
    testWidgets('late $mark response cannot alter B list or navigate', (
      tester,
    ) async {
      await loginA();
      final pending = Completer<http.Response>();
      handler = (r) async => mark && r.method == 'GET'
          ? listing([item(type: 'pasar')])
          : pending.future;
      await tester.pumpWidget(MaterialApp(home: NotifikasiScreen(api: api)));
      await tester.pump();
      await tester.pump();
      if (mark) {
        await tester.pumpAndSettle();
        await tester.tap(find.text('Notice 1'));
        await tester.pump();
      } else {
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      }
      await session.saveIfCurrent('B', user: {'id': 2, 'name': 'B'});
      await tester.pumpAndSettle();
      handler = (_) async => listing([item(id: 2)]);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: NotifikasiScreen(api: api),
        ),
      );
      await tester.pumpAndSettle();
      pending.complete(
        mark ? http.Response('{"success":true}', 200) : listing([item()]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Notice 2'), findsOneWidget);
      expect(find.text('Notice 1', skipOffstage: false), findsNothing);
      expect(find.byType(NotifikasiScreen), findsOneWidget);
      expect(session.metadata['user_name'], 'B');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
