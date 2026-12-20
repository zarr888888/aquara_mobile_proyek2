import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/samudera_branding.dart';
import '../widgets/auth_turnstile.dart';
import '../widgets/action_feedback.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/mobile_password.dart';
import '../services/auth_cooldown.dart';
import '../services/whatsapp_number.dart';
import 'home_screen.dart';
import 'login_screen.dart';
import 'register_screen.dart';
import 'lupa_password_screen.dart';
import 'otp_screen.dart';

enum AuthFormMode { login, register, reset }

class AuthFormScreen extends StatefulWidget {
  const AuthFormScreen({
    super.key,
    required this.mode,
    this.api,
    this.onAuthenticated,
  });
  final AuthFormMode mode;
  final ApiService? api;
  final VoidCallback? onAuthenticated;
  @override
  State<AuthFormScreen> createState() => _AuthFormScreenState();
}

class _AuthFormScreenState extends State<AuthFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  late final ApiService _api = widget.api ?? ApiService();
  bool _busy = false;
  bool _hidden = true;
  bool _linkGoogle = false;
  bool _googleCollision = false;
  String _method = 'wa';
  String? _message;
  Timer? _timer;
  Map<String, List<String>> _errors = {};
  bool get _register => widget.mode == AuthFormMode.register;
  bool get _reset => widget.mode == AuthFormMode.reset;
  int get _wait => AuthCooldown.instance.remaining('auth');

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _authenticated(String message) {
    _password.clear();
    if (ModalRoute.of(context)?.isCurrent == true) {
      final session = _api.session;
      final revision = session.revision;
      showActionFeedback(
        ScaffoldMessenger.of(context),
        message,
        stillRelevant: () => session.revision == revision,
      );
    }
    if (widget.onAuthenticated != null) {
      widget.onAuthenticated!();
      return;
    }
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
      (_) => false,
    );
  }

  void _exploreVisitorHome() {
    if (_busy || ModalRoute.of(context)?.isCurrent != true) return;
    FocusScope.of(context).unfocus();
    HomeScreen.openVisitorHome(context, _api);
  }

  void _failure(ApiResult<Object?> result, {bool passwordLogin = false}) {
    AuthCooldown.instance.record(result, 'auth');
    _errors = result.failure?.fieldErrors ?? {};
    _message =
        _errors['captcha_token']?.first ??
        (passwordLogin && result.statusCode == 401
            ? 'Email/nomor HP atau kata sandi salah.'
            : result.failure?.message ?? 'Permintaan gagal.');
    _form.currentState?.validate();
  }

  Future<void> _openOtp(
    OtpPurpose purpose,
    String identifier, {
    String? password,
  }) async {
    _password.clear();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => OtpScreen(
          identifier: identifier,
          purpose: purpose,
          method: purpose == OtpPurpose.register && identifier.contains('@')
              ? 'email'
              : _method,
          newPassword: password,
          api: _api,
          onAuthenticated: widget.onAuthenticated,
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (_busy || _wait > 0) return;
    setState(() {
      _errors = {};
      _message = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (_reset) {
        await _openOtp(
          OtpPurpose.reset,
          _email.text.trim(),
          password: _password.text,
        );
      } else if (_register) {
        final method = _method;
        final email = _email.text.trim();
        final phone = normalizeWhatsAppNumber(_phone.text) ?? '';
        final token = await _captcha(AuthCaptchaAction.register);
        if (!mounted || token == null) return;
        final result = await _api.registerUser(
          _name.text.trim(),
          email,
          phone,
          _password.text,
          method: method,
          captchaToken: token.isEmpty ? null : token,
        );
        if (!mounted) return;
        if (result.isSuccess) {
          final identifier = method == 'email' ? email : phone;
          final password = _password.text;
          _password.clear();
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => OtpScreen(
                identifier: identifier,
                purpose: OtpPurpose.register,
                method: method,
                registrationChannelLocked: true,
                newPassword: password,
                api: _api,
                onAuthenticated: widget.onAuthenticated,
              ),
            ),
          );
        } else {
          _failure(result);
        }
      } else {
        final id = _email.text.trim();
        final password = _password.text;
        final token = _linkGoogle
            ? null
            : await _captcha(AuthCaptchaAction.login);
        if (!mounted || (!_linkGoogle && token == null)) return;
        final result = _linkGoogle
            ? await _api.linkGoogle(
                id,
                password,
                captcha: () => _captcha(AuthCaptchaAction.googleLink),
              )
            : await _api.loginUser(
                id,
                password,
                captchaToken: token!.isEmpty ? null : token,
              );
        if (!mounted) return;
        if (result.isSuccess) {
          _authenticated(
            _linkGoogle
                ? 'Akun Google berhasil ditautkan. Anda sudah masuk.'
                : 'Login berhasil.',
          );
        } else if (!_linkGoogle && result.statusCode == 403) {
          await _openOtp(OtpPurpose.register, id, password: password);
        } else {
          _failure(result, passwordLogin: true);
        }
      }
    } catch (_) {
      if (mounted) {
        _message = 'Layanan autentikasi tidak tersedia. Silakan coba kembali.';
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _captcha(AuthCaptchaAction action) async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return null;
    final token = await requestAuthCaptcha(context, action);
    if (!mounted) return null;
    if (token == null) {
      _message = 'Verifikasi keamanan dibatalkan. Silakan coba lagi.';
    }
    return token;
  }

  Future<void> _google() async {
    if (_busy || _wait > 0) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await _api.loginWithGoogle(
        captcha: () => _captcha(AuthCaptchaAction.googleLogin),
      );
      if (!mounted) return;
      if (result.isSuccess) {
        _authenticated('Login dengan Google berhasil.');
      } else if (result.statusCode == 409) {
        _message =
            'Email Google cocok dengan akun yang sudah ada. Masuk seperti biasa, atau pilih Tautkan Google dengan kata sandi akun lama.';
        if (_register) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_message!)));
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => AuthFormScreen(
                mode: AuthFormMode.login,
                api: _api,
                onAuthenticated: widget.onAuthenticated,
              ),
            ),
          );
        } else {
          _googleCollision = true;
        }
      } else {
        _failure(result);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _server(String key) => _errors[key]?.join(' ');
  bool _validEmail(String v) =>
      v.length <= 255 && RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v);
  bool _validPhone(String v) => RegExp(
    r'^\+?[0-9]{10,15}$',
  ).hasMatch(v.replaceAll(RegExp(r'[ ()-]'), ''));

  Widget _passwordChecklist(BuildContext context) => ValueListenableBuilder(
    valueListenable: _password,
    builder: (context, value, _) {
      final met = value.text.runes.length >= 15;
      final colors = Theme.of(context).colorScheme;
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Panduan kata sandi',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Semantics(
              checked: met,
              child: Row(
                children: [
                  Icon(
                    met
                        ? Icons.check_circle_outline
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: met ? colors.primary : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Minimal 15 karakter')),
                ],
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Anjuran: gunakan frasa sandi yang panjang dan unik. Spasi diperbolehkan.',
            ),
          ],
        ),
      );
    },
  );

  static const _blue = Color(0xFF009FE3);
  static const _green = Color(0xFF8CC63F);

  Widget _socialLabel(String asset, String label) => Row(
    children: [
      Image.asset(asset, height: 24, width: 24, excludeFromSemantics: true),
      const SizedBox(width: 12),
      Expanded(child: Text(label, textAlign: TextAlign.center)),
    ],
  );

  Widget _layout(Widget form) {
    // Keep reset's original layout and inherited styling untouched.
    if (_reset) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: form,
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(color: _blue, width: 2),
          ),
          prefixIconColor: _blue,
          errorMaxLines: 4,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _register ? _green : _blue,
            foregroundColor: theme.brightness == Brightness.dark
                ? (_register
                      ? theme.colorScheme.onSecondary
                      : theme.colorScheme.onPrimary)
                : Colors.white,
            minimumSize: const Size(0, 55),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            textStyle: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.onSurface,
            minimumSize: const Size(0, 55),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(30),
            ),
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 48).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: form,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disabled = _busy || _wait > 0;
    final title = _register
        ? 'Daftar SAMUDERA'
        : _reset
        ? 'Reset kata sandi'
        : 'Masuk SAMUDERA';
    final form = Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_reset) ...[
            if (!_register) ...[
              Image.asset(
                samuderaLogoAsset,
                height: 120,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
              const SizedBox(height: 24),
            ],
            Text(
              _register ? 'Buat Akun Baru' : 'Selamat Datang di SAMUDERA',
              textAlign: _register ? TextAlign.start : TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: _register ? 26 : 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _register
                  ? 'Daftar di SAMUDERA untuk bergabung dengan komunitas pembudidaya Indramayu'
                  : 'Silakan masuk untuk melanjutkan',
              textAlign: _register ? TextAlign.start : TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 40),
          ],
          if (_register)
            TextFormField(
              controller: _name,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Nama lengkap',
                prefixIcon: Icon(Icons.person_outline),
              ),
              validator: (v) =>
                  _server('name') ??
                  ((v ?? '').trim().isEmpty || v!.length > 255
                      ? 'Nama wajib, maksimal 255 karakter.'
                      : null),
            ),
          if (_register) const SizedBox(height: 16),
          TextFormField(
            controller: _email,
            enabled: !_busy,
            keyboardType: _register
                ? TextInputType.emailAddress
                : TextInputType.text,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              prefixIcon: _reset
                  ? null
                  : Icon(
                      _register ? Icons.email_outlined : Icons.person_outline,
                    ),
              labelText: !_register
                  ? 'Email / nomor HP'
                  : _method == 'email'
                  ? 'Email'
                  : 'Email (opsional)',
            ),
            validator: (v) {
              final value = (v ?? '').trim();
              if (_register) {
                return _server('email') ??
                    (value.isEmpty
                        ? (_method == 'email'
                              ? 'Isi email untuk menerima OTP.'
                              : null)
                        : (!_validEmail(value)
                              ? 'Masukkan alamat email yang valid.'
                              : null));
              }
              return _server(_register ? 'email' : 'login_id') ??
                  (_validEmail(value) ||
                          (!_register &&
                              (_validPhone(value) ||
                                  (!_reset &&
                                      value.isNotEmpty &&
                                      value.length <= 255 &&
                                      !value.contains('@'))))
                      ? null
                      : 'Masukkan email atau nomor HP yang valid.');
            },
          ),
          if (!_reset) const SizedBox(height: 16),
          if (_register)
            TextFormField(
              controller: _phone,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: _method == 'wa'
                    ? 'Nomor WhatsApp'
                    : 'Nomor WhatsApp (opsional)',
                prefixIcon: const Icon(Icons.phone_android),
              ),
              validator: (v) =>
                  _server('phone') ??
                  ((v ?? '').trim().isEmpty
                      ? (_method == 'wa'
                            ? 'Isi nomor WhatsApp untuk menerima OTP.'
                            : null)
                      : (normalizeWhatsAppNumber(v!) == null
                            ? 'Masukkan nomor WhatsApp yang valid.'
                            : null)),
            ),
          if (_register) const SizedBox(height: 16),
          TextFormField(
            controller: _password,
            enabled: !_busy,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: [
              _register || _reset
                  ? AutofillHints.newPassword
                  : AutofillHints.password,
            ],
            decoration: InputDecoration(
              labelText: _reset ? 'Kata sandi baru' : 'Kata sandi',
              prefixIcon: _reset ? null : const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: 'Tampilkan/sembunyikan kata sandi',
                onPressed: _busy
                    ? null
                    : () => setState(() => _hidden = !_hidden),
                icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
              ),
            ),
            validator: (v) {
              final value = v ?? '';
              return _server(_reset ? 'new_password' : 'password') ??
                  (_register || _reset
                      ? mobilePasswordError(value)
                      : (value.isEmpty ? 'Masukkan kata sandi.' : null));
            },
          ),
          if (_register || _reset) _passwordChecklist(context),
          if (!_register && !_reset) ...[
            const SizedBox(height: 8),
            const Text('Tip: gunakan frasa sandi panjang dan unik.'),
            if (_linkGoogle)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _linkGoogle = false;
                        _message = null;
                      }),
                child: const Text('Masuk biasa tanpa menautkan'),
              ),
            if (!_linkGoogle && _googleCollision)
              TextButton(
                onPressed: disabled
                    ? null
                    : () => setState(() => _linkGoogle = true),
                child: const Text(
                  'Gunakan kata sandi lama untuk menautkan Google',
                ),
              ),
          ],
          const SizedBox(height: 16),
          if (_register || _reset)
            DropdownButtonFormField<String>(
              initialValue: _method,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Kanal OTP',
                prefixIcon: _reset
                    ? null
                    : const Icon(Icons.verified_user_outlined),
              ),
              items: const [
                DropdownMenuItem(value: 'wa', child: Text('WhatsApp')),
                DropdownMenuItem(value: 'email', child: Text('Email')),
              ],
              onChanged: _busy
                  ? null
                  : (v) => setState(() {
                      _method = v!;
                      if (_register) {
                        _errors = {};
                        _message = null;
                        _form.currentState?.validate();
                      }
                    }),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _message!,
                key: const Key('auth_error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_wait > 0) Text('Tunggu $_wait detik sebelum mencoba kembali.'),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: disabled ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(),
                  )
                : Text(
                    _register
                        ? 'Daftar'
                        : _reset
                        ? 'Lanjut verifikasi OTP'
                        : _linkGoogle
                        ? 'Tautkan Google'
                        : 'Masuk',
                  ),
          ),
          if (widget.mode == AuthFormMode.login)
            TextButton(
              onPressed: _busy ? null : _exploreVisitorHome,
              child: const Text('Jelajahi Layanan Pengunjung'),
            ),
          if (!_reset) ...[
            const SizedBox(height: 30),
            const Text('Metode login lainnya', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: disabled
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => OtpScreen(
                            identifier: '',
                            purpose: OtpPurpose.login,
                            method: 'wa',
                            api: _api,
                            onAuthenticated: widget.onAuthenticated,
                          ),
                        ),
                      );
                      if (mounted) setState(() => _busy = false);
                    },
              child: _socialLabel(
                'assets/icons/whatsapp.png',
                'Masuk dengan WhatsApp',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: disabled ? null : _google,
              child: _socialLabel(
                'assets/icons/google.png',
                'Masuk dengan Google',
              ),
            ),
          ],
          if (!_register && !_reset) ...[
            const SizedBox(height: 24),
            const Text('Belum punya akun?', textAlign: TextAlign.center),
            TextButton(
              onPressed: disabled
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegisterScreen(
                          api: _api,
                          onAuthenticated: widget.onAuthenticated,
                        ),
                      ),
                    ),
              child: const Text('Buat akun'),
            ),
            TextButton(
              onPressed: disabled
                  ? null
                  : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LupaPasswordScreen(api: _api),
                      ),
                    ),
              child: const Text('Lupa kata sandi?'),
            ),
          ],
          if (_register || _reset)
            TextButton(
              onPressed: disabled
                  ? null
                  : () => Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => LoginScreen(api: _api)),
                    ),
              child: const Text('Kembali ke login'),
            ),
        ],
      ),
    );
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        backgroundColor: _reset ? null : Theme.of(context).colorScheme.surface,
        appBar: _reset
            ? AppBar(title: Text(title))
            : _register
            ? AppBar()
            : null,
        body: SafeArea(child: _layout(form)),
      ),
    );
  }
}
