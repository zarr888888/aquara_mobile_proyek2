import 'package:flutter/material.dart';
import '../widgets/samudera_branding.dart';
import 'home_screen.dart';
import 'onboarding_screen.dart';
import '../services/api_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.api});
  final ApiService? api;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final _api = widget.api ?? ApiService();
  @override
  void initState() {
    super.initState();
    _checkDestination();
  }

  Future<void> _checkDestination() async {
    try {
      final session = _api.session;
      final owner = await session.snapshot();
      if (!mounted) return;
      if (owner.isAuthenticated) {
        final result = await _api.currentUser();
        if (!mounted || !session.matches(owner)) {
          if (mounted && !session.hasSession) _openHome();
          return;
        }
        if (!result.isSuccess) {
          setState(() => _error = result.failure!.message);
          return;
        }
      } else {
        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        if (prefs.getBool('showOnboarding') ?? true) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => OnboardingScreen(api: _api),
            ),
          );
          return;
        }
      }
      if (mounted) _openHome();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Sesi aman tidak dapat dibuka. Coba kembali setelah perangkat terbuka.',
        );
      }
    }
  }

  void _openHome() => Navigator.pushReplacement(
    context,
    MaterialPageRoute<void>(builder: (_) => HomeScreen(api: _api)),
  );

  String? _error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        color: const Color(0xFF009FE3),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(_error!, textAlign: TextAlign.center),
                  ),
                  FilledButton(
                    onPressed: () {
                      setState(() => _error = null);
                      _checkDestination();
                    },
                    child: const Text('Coba kembali'),
                  ),
                ],
                Container(
                  padding: const EdgeInsets.only(top: 20, bottom: 20),
                  child: Image.asset(
                    samuderaLogoAsset,
                    height: 180,
                    semanticLabel: 'Logo SAMUDERA',
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  "SAMUDERA",
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  "Solusi Digital PERIKANAN & KELAUTAN",
                  style: GoogleFonts.poppins(
                    color: Colors.white.withOpacity(0.9),
                    fontSize: 14,
                    fontWeight: FontWeight.w500, // Medium
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
