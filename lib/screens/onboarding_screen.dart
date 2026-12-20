import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';

import '../widgets/onboarding_gombyang.dart';
import '../widgets/samudera_theme.dart';
import 'home_screen.dart';

const _slides = [
  (
    title: 'Kenalan dengan Gombyang',
    dialog:
        'Halo, aku Gombyang! Aku akan menemanimu mengenal SAMUDERA, '
        'aplikasi layanan perikanan dan kelautan untuk masyarakat Indramayu.',
  ),
  (
    title: 'Cuaca dan Tempat Pelelangan Ikan',
    dialog:
        'Mau cek prakiraan BMKG untuk Karangsong atau Eretan? Buka Cuaca '
        'Maritim. Kalau mencari tempat pelelangan ikan, buka Daftar TPI.',
  ),
  (
    title: 'Butuh Bantuan?',
    dialog:
        'Kalau bingung cara memakai fitur, buka Tanya Gombyang. Kalau ingin '
        'berkonsultasi dengan Dinas, buka Konsultasi → WhatsApp Penyuluh.',
  ),
  (
    title: 'Yuk, Jelajahi Beranda!',
    dialog:
        'Kamu bisa mulai menjelajahi Beranda sebagai tamu. Kalau ingin '
        'memakai fitur yang memerlukan akun, masuk dulu, ya!',
  ),
];

const _deepOcean = Color(0xFF053457);
const _ink = Color(0xFF123550);

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.api});
  final ApiService? api;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;
  bool _finishing = false;
  late final AppLifecycleListener _lifecycle;
  late bool _foreground;

  @override
  void initState() {
    super.initState();
    final initialState = WidgetsBinding.instance.lifecycleState;
    _foreground =
        initialState == null || initialState == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => setState(() {
        _foreground = state == AppLifecycleState.resumed;
      }),
    );
  }

  Future<void> _finishOnboarding() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool('showOnboarding', false)) {
        throw StateError('Onboarding preference was not saved.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _finishing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Belum bisa menyimpan. Coba lagi, ya.')),
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(HomeScreen.mainRoute(widget.api));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lastPage = _slides.length - 1;
    final onLastPage = _page == lastPage;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final animate =
        !reduceMotion &&
        _foreground &&
        !_finishing &&
        TickerMode.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final brandStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: _deepOcean,
      letterSpacing: 2.4,
      fontWeight: FontWeight.w800,
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: SamuderaColors.blue,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  'SAMUDERA',
                  style: brandStyle,
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _slides.length,
                  onPageChanged: (index) => setState(() => _page = index),
                  itemBuilder: (context, index) => _GombyangSlide(
                    index: index,
                    active: index == _page,
                    animate: animate,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Column(
                  children: [
                    Semantics(
                      label: 'Halaman ${_page + 1} dari ${_slides.length}',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(_slides.length, (index) {
                          final active = index == _page;
                          return AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 21 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: active
                                  ? _deepOcean
                                  : const Color(0xFFFFFAFA),
                              borderRadius: BorderRadius.circular(8),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (onLastPage)
                      FilledButton(
                        style: _primaryButton,
                        onPressed: _finishing ? null : _finishOnboarding,
                        child: const Text(
                          'Jelajahi Beranda',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: _deepOcean,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () => _controller.jumpToPage(lastPage),
                            child: const Text('Lewati'),
                          ),
                          FilledButton(
                            style: _primaryButton,
                            onPressed: () {
                              final next = math.min(_page + 1, lastPage);
                              if (reduceMotion) {
                                _controller.jumpToPage(next);
                              } else {
                                _controller.animateToPage(
                                  next,
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOutCubic,
                                );
                              }
                            },
                            child: const Text('Lanjut'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static final _primaryButton = FilledButton.styleFrom(
    foregroundColor: _deepOcean,
    backgroundColor: Colors.white,
    minimumSize: const Size(48, 48),
  );
}

class _GombyangSlide extends StatelessWidget {
  const _GombyangSlide({
    required this.index,
    required this.active,
    required this.animate,
  });

  final int index;
  final bool active;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final slide = _slides[index];
    final typography = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final mascotSize = math.min(
          math.max(0.0, constraints.maxWidth - 64),
          (constraints.maxHeight * .42).clamp(112.0, 280.0),
        );
        return SingleChildScrollView(
          key: PageStorageKey('onboarding-slide-$index'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: math.max(0, constraints.maxHeight - 24),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Text(
                    slide.title,
                    textAlign: TextAlign.center,
                    style: typography.headlineSmall?.copyWith(
                      color: _deepOcean,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _SpeechBalloon(text: slide.dialog),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: OnboardingGombyang(
                    size: mascotSize,
                    active: active,
                    animate: animate,
                    greeting: index == 0,
                    invitation: index == _slides.length - 1,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SpeechBalloon extends StatelessWidget {
  const _SpeechBalloon({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 480),
    child: CustomPaint(
      painter: const _BalloonShape(),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyLarge?.copyWith(color: _ink, height: 1.4),
          ),
        ),
      ),
    ),
  );
}

class _BalloonShape extends CustomPainter {
  const _BalloonShape();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final base = size.height - 12;
    final paint = Paint()..color = Colors.white;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(0, 0, size.width, base),
        const Radius.circular(22),
      ),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(center - 13, base - 2)
        ..lineTo(center + 13, base - 2)
        ..quadraticBezierTo(center + 3, base + 11, center, size.height)
        ..quadraticBezierTo(center - 3, base + 11, center - 13, base - 2)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _BalloonShape oldDelegate) => false;
}
