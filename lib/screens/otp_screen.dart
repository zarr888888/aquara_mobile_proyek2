import '../widgets/session_boundary.dart';
import 'dart:async';
import '../widgets/auth_turnstile.dart';
import '../widgets/action_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/auth_cooldown.dart';
import '../services/whatsapp_number.dart';
import 'home_screen.dart';
import 'login_screen.dart';

enum OtpPurpose {
  register,
  login,
  reset,
  contact,
  delete;

  bool get _requiresSession => this == contact || this == delete;
}

class OtpScreen extends StatelessWidget {
  const OtpScreen({
    super.key,
    required this.identifier,
    required this.purpose,
    required this.method,
    this.registrationChannelLocked = false,
    this.newPassword,
    this.api,
    this.onAuthenticated,
    this.cooldown,
  });
  final String identifier;
  final OtpPurpose purpose;
  final String method;
  final bool registrationChannelLocked;
  final String? newPassword;
  final ApiService? api;
  final VoidCallback? onAuthenticated;
  final AuthCooldown? cooldown;
  @override
  Widget build(BuildContext context) {
    Widget content() => _OtpScreenContent(
      identifier: identifier,
      purpose: purpose,
      method: method,
      registrationChannelLocked: registrationChannelLocked,
      newPassword: newPassword,
      api: api,
      onAuthenticated: onAuthenticated,
      cooldown: cooldown ?? AuthCooldown.instance,
    );
    if (!purpose._requiresSession) {
      return content();
    }
    return SessionBoundary(api: api, builder: (_) => content());
  }
}

class _OtpScreenContent extends StatefulWidget {
  const _OtpScreenContent({
    required this.identifier,
    required this.purpose,
    required this.method,
    required this.registrationChannelLocked,
    this.newPassword,
    this.api,
    this.onAuthenticated,
    required this.cooldown,
  });
  final String identifier;
  final OtpPurpose purpose;
  final String method;
  final bool registrationChannelLocked;
  final String? newPassword;
  final ApiService? api;
  final VoidCallback? onAuthenticated;
  final AuthCooldown cooldown;
  @override
  State<_OtpScreenContent> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<_OtpScreenContent> {
  final _form = GlobalKey<FormState>();
  final _otp = TextEditingController();
  final _currentPassword = TextEditingController();
  late final _identifier = TextEditingController(text: widget.identifier);
  late final ApiService _api = widget.api ?? ApiService();
  late final int _ownerRevision = _api.session.revision;
  bool get _current =>
      !widget.purpose._requiresSession ||
      _ownerRevision == _api.session.revision;
  bool get _waLogin => widget.purpose == OtpPurpose.login;
  bool get _waContact =>
      widget.purpose == OtpPurpose.contact && _method == 'wa';
  late String _method = widget.method;
  bool _busy = false;
  bool _sent = false;
  bool _needsNewCode = false;
  DateTime? _expires;
  String? _message;
  Timer? _timer;
  int get _wait => widget.cooldown.remaining('otp');
  bool get _expired => _expires != null && !DateTime.now().isBefore(_expires!);
  bool get _canVerify => _sent && !_expired && !_needsNewCode && !_busy;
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
    _otp.dispose();
    _currentPassword.dispose();
    _identifier.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || _wait > 0) return;
    if (_waContact && _currentPassword.text.isEmpty) {
      setState(() => _message = 'Masukkan kata sandi akun untuk mengirim OTP.');
      return;
    }
    final input = _identifier.text.trim();
    final id = _waLogin ? normalizeWhatsAppNumber(input) : input;
    if (id == null) {
      setState(() => _message = 'Masukkan nomor WhatsApp yang valid.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final action = switch (widget.purpose) {
        OtpPurpose.register => AuthCaptchaAction.registerOtp,
        OtpPurpose.login => AuthCaptchaAction.loginOtp,
        OtpPurpose.reset => AuthCaptchaAction.resetOtp,
        _ => null,
      };
      String? captchaToken;
      if (action != null) {
        final token = await requestAuthCaptcha(context, action);
        if (!mounted || !_current) return;
        if (token == null) {
          _message = 'Verifikasi keamanan dibatalkan. OTP tidak dikirim.';
          return;
        }
        captchaToken = token.isEmpty ? null : token;
      }
      final result = await switch (widget.purpose) {
        OtpPurpose.register => _api.requestRegistrationOtp(
          id,
          _method,
          password: widget.newPassword ?? '',
          captchaToken: captchaToken,
        ),
        OtpPurpose.login => _api.sendOtpWa(id, captchaToken: captchaToken),
        OtpPurpose.reset => _api.requestResetOtp(
          id,
          _method,
          captchaToken: captchaToken,
        ),
        OtpPurpose.contact => _api.requestUbahKontakOtp(
          id,
          _method,
          oldPassword: _waContact ? _currentPassword.text : null,
        ),
        OtpPurpose.delete => _api.requestHapusAkunOtp(_method),
      };
      if (!mounted || !_current) return;
      if (result.isSuccess) {
        _sent = true;
        _needsNewCode = false;
        _otp.clear();
        _expires = DateTime.now().add(const Duration(minutes: 5));
        widget.cooldown.wait('otp', const Duration(seconds: 60));
        _message = widget.purpose == OtpPurpose.reset
            ? 'Jika kontak tersimpan sudah terverifikasi, kode dapat dikirim. Gunakan kode terbaru.'
            : _method == 'wa'
            ? 'Permintaan kode diterima. Periksa WhatsApp dan gunakan kode terbaru.'
            : 'Kode dikirim. Berlaku 5 menit. Gunakan kode terbaru.';
      } else {
        _error(result, sending: true);
      }
    } catch (_) {
      if (mounted && _current) {
        _message = 'Tidak dapat mengirim OTP. Silakan coba kembali.';
      }
    } finally {
      if (mounted && _current) {
        _currentPassword.clear();
        setState(() => _busy = false);
      }
    }
  }

  void _error(ApiResult<Object?> result, {bool sending = false}) {
    if (result.failure?.kind == ApiErrorKind.unauthenticated) {
      if (widget.purpose._requiresSession) {
        return;
      }
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => LoginScreen(api: _api)),
        (_) => false,
      );
      return;
    }
    _message =
        result.failure?.fieldErrors['captcha_token']?.first ??
        (result.statusCode == 422 &&
                widget.purpose == OtpPurpose.reset &&
                result.failure?.fieldErrors.containsKey('new_password') == true
            ? '${result.failure!.fieldErrors['new_password']!.join(' ')} Kembali untuk mengganti kata sandi.'
            : sending && result.statusCode == 503
            ? (_method == 'wa'
                  ? 'OTP WhatsApp tidak dapat dikirim. Periksa apakah nomor diizinkan untuk pengujian atau coba lagi nanti.'
                  : 'OTP email tidak dapat dikirim. Silakan coba lagi nanti.')
            : sending && result.statusCode == 422
            ? result.failure?.fieldErrors['old_password']?.first ??
                  result.failure?.fieldErrors['target_contact']?.first ??
                  result.failure?.fieldErrors['method']?.first ??
                  result.failure?.fieldErrors['phone']?.first ??
                  result.failure?.message ??
                  'Data pengiriman OTP tidak valid.'
            : result.statusCode == 409 && widget.purpose == OtpPurpose.register
            ? 'Akun sudah aktif. Silakan masuk.'
            : result.statusCode == 403 && widget.purpose == OtpPurpose.login
            ? 'Nomor belum dapat digunakan untuk login WhatsApp. Masuk dengan kata sandi atau daftar dahulu.'
            : result.statusCode == 401 &&
                  sending &&
                  widget.purpose == OtpPurpose.register
            ? 'Kredensial pendaftaran tidak valid. Kembali dan masuk dengan kata sandi akun tersebut.'
            : result.statusCode == 401
            ? 'Kode OTP salah, kedaluwarsa, atau sudah digunakan.'
            : result.failure?.message ?? 'Verifikasi gagal.');
    if (result.statusCode == 429) {
      widget.cooldown.record(result, 'otp');
      _needsNewCode = true;
      _message =
          '${_message!} Setelah waktu tunggu, minta kode baru sebelum verifikasi.';
    }
  }

  Future<void> _verify() async {
    if (!_canVerify || !_form.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    final session = _api.session;
    final purpose = widget.purpose;
    final method = _method;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final input = _identifier.text.trim();
      final id = _waLogin ? normalizeWhatsAppNumber(input)! : input;
      final result = await switch (widget.purpose) {
        OtpPurpose.register => _api.verifyRegistrationOtp(
          id,
          _otp.text,
          password: widget.newPassword ?? '',
          method: _method,
        ),
        OtpPurpose.login => _api.verifyOtpWa(id, _otp.text),
        OtpPurpose.reset => _api.resetPasswordWithOtp(
          id,
          _otp.text,
          widget.newPassword ?? '',
        ),
        OtpPurpose.contact => _api.ubahKontak(_method, id, _otp.text),
        OtpPurpose.delete => _api.hapusAkun(_otp.text),
      };
      if (purpose._requiresSession && result.isSuccess) {
        // Successful mutations revoke this session before their future returns.
        final expectedRevision = _ownerRevision + 1;
        showActionFeedback(
          messenger,
          purpose == OtpPurpose.delete
              ? 'Akun berhasil dihapus.'
              : '${method == 'wa' ? 'Nomor WhatsApp' : 'Email'} berhasil diubah. Silakan masuk kembali.',
          stillRelevant: () =>
              !session.hasSession && session.revision == expectedRevision,
        );
        return;
      }
      if (!mounted || !_current) return;
      if (result.isSuccess) {
        _otp.clear();
        final revision = session.revision;
        showActionFeedback(messenger, switch (purpose) {
          OtpPurpose.register =>
            'Akun berhasil diverifikasi. Anda sudah masuk.',
          OtpPurpose.login => 'Login dengan WhatsApp berhasil.',
          OtpPurpose.reset =>
            'Kata sandi berhasil diubah. Silakan masuk kembali.',
          OtpPurpose.contact ||
          OtpPurpose.delete => throw StateError('Unexpected OTP result'),
        }, stillRelevant: () => session.revision == revision);
        if (widget.purpose == OtpPurpose.register ||
            widget.purpose == OtpPurpose.login) {
          if (widget.onAuthenticated != null) {
            widget.onAuthenticated!();
          } else {
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(builder: (_) => const HomeScreen()),
              (_) => false,
            );
          }
        } else if (widget.purpose == OtpPurpose.reset) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (_) => LoginScreen(api: _api)),
            (_) => false,
          );
        }
      } else {
        _error(result);
      }
    } catch (_) {
      if (mounted && _current) {
        _message = 'Tidak dapat memverifikasi OTP. Silakan coba kembali.';
      }
    } finally {
      if (mounted && _current) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Verifikasi OTP')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _waLogin
                          ? 'KIRIM KODE VERIFIKASI MELALUI NOMER WHATSAPP YANG MASIH AKTIF'
                          : widget.purpose == OtpPurpose.register
                          ? 'Akun belum aktif. Kirim kode untuk menyelesaikan verifikasi registrasi.'
                          : widget.purpose == OtpPurpose.delete
                          ? 'Konfirmasi penghapusan akun dengan OTP.'
                          : 'Kirim kode verifikasi melalui kanal yang dipilih.',
                    ),
                    if (widget.purpose != OtpPurpose.delete)
                      TextFormField(
                        controller: _identifier,
                        enabled:
                            widget.purpose == OtpPurpose.login &&
                            !_sent &&
                            !_busy,
                        keyboardType:
                            _waLogin ||
                                !widget.registrationChannelLocked ||
                                _method == 'wa'
                            ? TextInputType.phone
                            : TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: _waLogin
                              ? 'Masukkan nomor WhatsApp yang aktif'
                              : widget.registrationChannelLocked
                              ? (_method == 'wa'
                                    ? 'Nomor WhatsApp tujuan'
                                    : 'Email tujuan')
                              : 'Email / nomor tujuan atau akun',
                        ),
                      ),
                    if (widget.purpose == OtpPurpose.register ||
                        widget.purpose == OtpPurpose.reset ||
                        widget.purpose == OtpPurpose.delete)
                      DropdownButtonFormField<String>(
                        initialValue: _method,
                        decoration: const InputDecoration(
                          labelText: 'Kanal OTP',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'wa',
                            child: Text('WhatsApp'),
                          ),
                          DropdownMenuItem(
                            value: 'email',
                            child: Text('Email'),
                          ),
                        ],
                        onChanged:
                            _busy || _sent || widget.registrationChannelLocked
                            ? null
                            : (v) => setState(() => _method = v!),
                      ),
                    if (_waContact) ...[
                      const SizedBox(height: 16),
                      TextField(
                        controller: _currentPassword,
                        enabled: !_busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          labelText: 'Kata sandi akun',
                          helperText:
                              'Diperlukan setiap kali meminta OTP ke nomor baru.',
                          helperMaxLines: 2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _otp,
                      enabled: _sent && !_busy,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Kode OTP 6 digit',
                      ),
                      validator: (v) => RegExp(r'^[0-9]{6}$').hasMatch(v ?? '')
                          ? null
                          : 'OTP wajib tepat 6 digit.',
                    ),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(_message!),
                      ),
                    if (_expired)
                      const Text('Kode sudah kedaluwarsa. Minta kode baru.'),
                    if (_wait > 0)
                      Text('Kirim ulang tersedia dalam $_wait detik.'),
                    const Text(
                      'Kode baru menggantikan kode sebelumnya, termasuk kode untuk tujuan lain. Batas pengiriman dan percobaan ditentukan server.',
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _canVerify ? _verify : null,
                      child: const Text('Verifikasi'),
                    ),
                    OutlinedButton(
                      onPressed: _busy || _wait > 0 ? null : _send,
                      child: Text(_sent ? 'Kirim ulang OTP' : 'Kirim OTP'),
                    ),
                    if (_busy) const Center(child: CircularProgressIndicator()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
