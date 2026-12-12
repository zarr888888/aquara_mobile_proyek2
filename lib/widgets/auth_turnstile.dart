import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

enum AuthCaptchaAction {
  login('login'),
  register('register'),
  googleLogin('google_login'),
  googleLink('google_link'),
  registerOtp('register_otp'),
  loginOtp('login_otp'),
  resetOtp('reset_otp');

  const AuthCaptchaAction(this.value);
  final String value;
}

const _enabled = bool.fromEnvironment('SAMUDERA_TURNSTILE_ENABLED');
const _origin = String.fromEnvironment('SAMUDERA_TURNSTILE_ORIGIN');

Uri? authCaptchaPage(String origin, AuthCaptchaAction action) {
  final uri = Uri.tryParse(origin);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  return uri.replace(path: '/auth/mobile-turnstile/${action.value}');
}

bool allowsCaptchaNavigation(Uri page, String url, {required bool mainFrame}) {
  final uri = Uri.tryParse(url);
  if (mainFrame) return uri == page;
  if (url == 'about:blank' || url == 'about:srcdoc') return true;
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'challenges.cloudflare.com' &&
      uri.port == 443 &&
      !uri.authority.contains('@');
}

String? decodeCaptchaResult(Object result) {
  if (result is! String) return null;
  final Object? value = result.startsWith('"') ? jsonDecode(result) : result;
  return value is String && RegExp(r'^[!-~]{1,2048}$').hasMatch(value)
      ? value
      : null;
}

/// Empty means this build has the feature off; null means cancel/failure.
Future<String?> requestAuthCaptcha(
  BuildContext context,
  AuthCaptchaAction action,
) async {
  if (!_enabled) return '';
  FocusScope.of(context).unfocus();
  final page = authCaptchaPage(_origin, action);
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AuthCaptchaDialog(page: page),
  );
}

class AuthCaptchaDialog extends StatefulWidget {
  const AuthCaptchaDialog({super.key, required this.page});
  final Uri? page;

  @override
  State<AuthCaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<AuthCaptchaDialog> {
  WebViewController? _controller;
  Timer? _timer;
  Timer? _readinessTimer;
  String? _error;
  bool _ready = false;
  bool _taking = false;
  bool _finished = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final page = widget.page;
    final attempt = ++_attempt;
    bool active() => mounted && !_finished && _attempt == attempt;
    void fail(String message) {
      if (!active()) return;
      _attempt++;
      _timer?.cancel();
      _readinessTimer?.cancel();
      setState(() {
        _error = message;
        _ready = false;
        _controller = null;
      });
    }

    const loadError = 'Verifikasi gagal dimuat. Periksa koneksi dan coba lagi.';
    _timer?.cancel();
    _readinessTimer?.cancel();
    setState(() {
      _error = null;
      _ready = false;
      _taking = false;
      _controller = null;
    });
    if (page == null ||
        kIsWeb ||
        !{
          TargetPlatform.android,
          TargetPlatform.iOS,
        }.contains(defaultTargetPlatform)) {
      fail('Halaman verifikasi keamanan belum tersedia untuk build ini.');
      return;
    }
    _timer = Timer(const Duration(seconds: 20), () => fail(loadError));
    try {
      final controller = WebViewController();
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              allowsCaptchaNavigation(
                page,
                request.url,
                mainFrame: request.isMainFrame,
              )
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageStarted: (url) {
            if (!active()) return;
            if (!allowsCaptchaNavigation(page, url, mainFrame: true)) {
              fail(loadError);
              return;
            }
            _readinessTimer?.cancel();
            _readinessTimer = null;
            if (_ready) setState(() => _ready = false);
          },
          onPageFinished: (url) {
            if (active() &&
                allowsCaptchaNavigation(page, url, mainFrame: true)) {
              _timer?.cancel();
              _watchReadiness(controller, page, attempt);
            }
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != false) fail(loadError);
          },
          onHttpError: (error) {
            if (error.request?.uri == page) fail(loadError);
          },
          onSslAuthError: (error) {
            unawaited(error.cancel());
            fail('Sertifikat halaman verifikasi tidak tepercaya.');
          },
        ),
      );
      if (!active()) return;
      setState(() => _controller = controller);
      await controller.loadRequest(page);
    } catch (_) {
      fail(loadError);
    }
  }

  void _watchReadiness(WebViewController controller, Uri page, int attempt) {
    _readinessTimer?.cancel();
    // Read only a boolean from the exact top frame. Iframes get no native bridge.
    final expected = jsonEncode(page.toString());
    var checking = false;
    _readinessTimer = Timer.periodic(const Duration(milliseconds: 500), (
      timer,
    ) async {
      bool active() =>
          mounted &&
          !_finished &&
          !_taking &&
          _attempt == attempt &&
          identical(_readinessTimer, timer);
      if (checking || !active()) return;
      checking = true;
      var ready = false;
      try {
        final result = await controller.runJavaScriptReturningResult(
          'location.href === $expected && window.samuderaCaptchaReady?.() === true',
        );
        ready = result == true || result == 'true';
      } catch (_) {
        // No result from the trusted page: keep the button disabled.
      } finally {
        checking = false;
      }
      if (active() && _ready != ready) setState(() => _ready = ready);
    });
  }

  Future<void> _continue() async {
    final controller = _controller;
    final page = widget.page;
    final attempt = _attempt;
    if (!_ready || _taking || _finished || controller == null || page == null) {
      return;
    }
    setState(() {
      _ready = false;
      _taking = true;
    });
    try {
      if (await controller.currentUrl() != page.toString()) return;
      // Evaluate only in the trusted top frame. No native channel exposed to iframes.
      final result = await controller.runJavaScriptReturningResult(
        'location.href === ${jsonEncode(page.toString())} '
        '? (window.samuderaTakeCaptcha?.() ?? "") : ""',
      );
      if (!mounted ||
          _finished ||
          _attempt != attempt ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final token = decodeCaptchaResult(result);
      if (token == null) {
        return;
      }
      _finished = true;
      Navigator.of(context).pop(token);
    } catch (_) {
      if (mounted && !_finished && _attempt == attempt) {
        _readinessTimer?.cancel();
        setState(() {
          _controller = null;
          _ready = false;
          _error = 'Verifikasi tidak dapat dibaca. Silakan coba lagi.';
        });
      }
    } finally {
      if (mounted && !_finished && _attempt == attempt) {
        setState(() => _taking = false);
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _readinessTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
    title: const Text('Verifikasi keamanan'),
    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    content: SizedBox(
      width: 430,
      height: 190,
      child: _error != null
          ? Center(child: SingleChildScrollView(child: Text(_error!)))
          : _controller == null
          ? const Center(child: CircularProgressIndicator())
          : WebViewWidget(key: ValueKey(_attempt), controller: _controller!),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      TextButton(onPressed: _load, child: const Text('Coba lagi')),
      TextButton(
        onPressed: _ready ? _continue : null,
        child: const Text('Lanjutkan'),
      ),
    ],
  );
}
