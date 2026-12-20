import 'package:flutter/material.dart';

import '../screens/login_screen.dart';
import '../services/api_service.dart';

/// A login from public content returns to the original route (also via OTP).
class VisitorAccess {
  static final _prompting = Expando<bool>();

  static Future<bool> login(BuildContext context, ApiService api) async {
    final origin = ModalRoute.of(context);
    if (origin?.isCurrent != true) return false;
    final navigator = Navigator.of(context);
    await navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          api: api,
          onAuthenticated: () => navigator.popUntil((route) => route == origin),
        ),
      ),
    );
    return navigator.mounted && origin!.isCurrent && api.session.hasSession;
  }

  static Future<bool> require(BuildContext context, ApiService api) async {
    if (api.session.hasSession) return true;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (_prompting[navigator] == true ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _prompting[navigator] = true;
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Login diperlukan'),
          content: const Text('Silakan login untuk menggunakan fitur ini.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Ya, Lanjut Login'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Tidak, Lanjut Akses Pengunjung'),
            ),
          ],
        ),
      );
      if (accepted != true || !context.mounted) return false;
      return await login(context, api);
    } finally {
      _prompting[navigator] = false;
    }
  }

  static Future<void> open(
    BuildContext context,
    ApiService api,
    Widget page,
  ) async {
    // Do not replay a tap after authentication; the origin remains available.
    if (!api.session.hasSession) {
      await require(context, api);
      return;
    }
    if (ModalRoute.of(context)?.isCurrent != true) return;
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => page));
  }
}
