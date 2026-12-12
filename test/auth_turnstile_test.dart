import 'package:aquara_mobile/widgets/auth_turnstile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// The interface is provided by the existing webview_flutter dependency.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  test('only configured HTTPS origin and fixed action path form the page', () {
    for (final origin in [
      'http://mobile.example.test',
      'https://mobile.example.test/admin',
      'https://user@mobile.example.test',
      'https://mobile.example.test?site=other',
      'https://mobile.example.test#path',
    ]) {
      expect(authCaptchaPage(origin, AuthCaptchaAction.login), isNull);
    }
    expect(
      authCaptchaPage(
        'https://mobile.example.test:8443',
        AuthCaptchaAction.resetOtp,
      ).toString(),
      'https://mobile.example.test:8443/auth/mobile-turnstile/reset_otp',
    );
  });

  test('navigation rejects other pages, hosts, ports and schemes', () {
    final page = authCaptchaPage(
      'https://mobile.example.test',
      AuthCaptchaAction.login,
    )!;
    expect(allowsCaptchaNavigation(page, '$page', mainFrame: true), isTrue);
    for (final url in [
      '$page?next=other',
      'https://mobile.example.test/auth/mobile-turnstile/register',
      'https://challenges.cloudflare.com/widget',
      'http://mobile.example.test/auth/mobile-turnstile/login',
    ]) {
      expect(allowsCaptchaNavigation(page, url, mainFrame: true), isFalse);
    }
    expect(
      allowsCaptchaNavigation(
        page,
        'https://challenges.cloudflare.com/frame',
        mainFrame: false,
      ),
      isTrue,
    );
    expect(
      allowsCaptchaNavigation(page, 'about:srcdoc', mainFrame: false),
      isTrue,
    );
    expect(
      allowsCaptchaNavigation(
        page,
        'https://challenges.cloudflare.com.evil.test/frame',
        mainFrame: false,
      ),
      isFalse,
    );
    expect(
      allowsCaptchaNavigation(
        page,
        'https://challenges.cloudflare.com:8443/frame',
        mainFrame: false,
      ),
      isFalse,
    );
  });

  test('only a bounded token leaves the WebView on Android and iOS', () {
    expect(decodeCaptchaResult('"token.value"'), 'token.value');
    expect(decodeCaptchaResult('token.value'), 'token.value');
    for (final result in ['', '""', 'two words', 'a' * 2049, false, 1]) {
      expect(decodeCaptchaResult(result), isNull);
    }
  });

  testWidgets(
    'Lanjutkan follows verification, expiry, failure and retry',
    (tester) async {
      final platform = _CaptchaPlatform();
      final originalPlatform = WebViewPlatform.instance;
      WebViewPlatform.instance = platform;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        if (originalPlatform != null) {
          WebViewPlatform.instance = originalPlatform;
        }
      });

      final page = authCaptchaPage(
        'https://mobile.example.test',
        AuthCaptchaAction.login,
      )!;
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => AuthCaptchaDialog(page: page),
                  );
                },
                child: const Text('Buka'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      bool enabled() => tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Lanjutkan'))
          .enabled;
      Future<void> refresh() async {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }

      await refresh();
      expect(
        enabled(),
        isFalse,
        reason: 'Page load does not finish the CAPTCHA',
      );
      platform.controller.readiness = 'true';
      await refresh();
      expect(enabled(), isTrue);
      platform.controller.readiness = false;
      await refresh();
      expect(enabled(), isFalse, reason: 'The page cleared the expired token');
      platform.controller.readiness = true;
      await refresh();
      expect(enabled(), isTrue);
      platform.controller.readiness = StateError('WebView evaluation failed');
      await refresh();
      expect(enabled(), isFalse);
      final old = platform.controller;
      await tester.tap(find.text('Coba lagi'));
      await tester.pumpAndSettle();
      expect(platform.controller, isNot(same(old)));
      old.readiness = true;
      await refresh();
      expect(enabled(), isFalse);
      platform.controller.readiness = true;
      await refresh();
      await tester.tap(find.text('Lanjutkan'));
      await tester.pumpAndSettle();
      expect(result, 'mock-captcha-token');
      expect(platform.controller.takes, 1);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}

class _CaptchaPlatform extends WebViewPlatform {
  late _CaptchaController controller;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => controller = _CaptchaController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _CaptchaDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _CaptchaView(params);
}

class _CaptchaController extends PlatformWebViewController {
  _CaptchaController(super.params) : super.implementation();
  late _CaptchaDelegate delegate;
  String? url;
  Object readiness = false;
  int takes = 0;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode mode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {
    delegate = handler as _CaptchaDelegate;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    url = params.uri.toString();
    delegate.finished(url!);
  }

  @override
  Future<String?> currentUrl() async => url;

  @override
  Future<Object> runJavaScriptReturningResult(String script) async {
    if (script.contains('samuderaTakeCaptcha')) {
      takes++;
      return 'mock-captcha-token';
    }
    expect(script, contains('location.href ==='));
    expect(script, contains('samuderaCaptchaReady'));
    if (readiness is Error) throw readiness;
    return readiness;
  }
}

class _CaptchaDelegate extends PlatformNavigationDelegate {
  _CaptchaDelegate(super.params) : super.implementation();
  late PageEventCallback finished;

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async =>
      finished = callback;
  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {}
  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback callback) async {}
  @override
  Future<void> setOnSSlAuthError(SslAuthErrorCallback callback) async {}
}

class _CaptchaView extends PlatformWebViewWidget {
  _CaptchaView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
