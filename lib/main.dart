import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'services/session_service.dart';
import 'widgets/session_boundary.dart';
import 'widgets/samudera_theme.dart';
import 'screens/splash_screen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

Future<void> _stage(String name, Future<void> Function() action) async {
  final timer = Stopwatch()..start();
  if (kDebugMode) debugPrint('startup $name.start 0ms');
  try {
    await action();
    if (kDebugMode) {
      debugPrint('startup $name.done ${timer.elapsedMilliseconds}ms');
    }
  } catch (_) {
    if (kDebugMode) {
      debugPrint('startup $name.failed ${timer.elapsedMilliseconds}ms');
    }
    rethrow;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await restoreSamuderaTheme();
  runApp(const MyApp());
}

Future<void> _retireLegacyPush() async {
  try {
    await _stage('firebase', () async {
      await Firebase.initializeApp();
    });

    await Future.wait([
      for (final topic in ['all_users', 'info_pasar'])
        FirebaseMessaging.instance.unsubscribeFromTopic(topic),
      FlutterLocalNotificationsPlugin().cancelAll(),
    ]);
  } catch (_) {
    // Stage diagnostics omit exception details.
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<int>? _sessionSubscription;
  int _revision = SessionService.instance.revision;
  bool _hadSession = SessionService.instance.hasSession;

  @override
  void initState() {
    super.initState();
    _sessionSubscription = SessionService.instance.changes.listen((revision) {
      if (!mounted) return;
      final session = SessionService.instance;
      if (_hadSession && revision != _revision) {
        final navigator = _navigatorKey.currentState;
        if (navigator != null) SessionNavigation.leaveNavigator(navigator);
      }
      _revision = revision;
      _hadSession = session.hasSession;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (kDebugMode) {
        debugPrint(
          'startup first_frame.done ${_startupClock.elapsedMilliseconds}ms',
        );
      }
      unawaited(_retireLegacyPush());
    });
  }

  final _startupClock = Stopwatch()..start();

  @override
  void dispose() {
    _sessionSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeNotifier,
      builder: (_, ThemeMode currentMode, _) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          debugShowCheckedModeBanner: false,
          title: 'AQUARA',
          themeMode: currentMode,

          theme: samuderaTheme(Brightness.light),
          darkTheme: samuderaTheme(Brightness.dark),

          home: const SplashScreen(),
        );
      },
    );
  }
}
