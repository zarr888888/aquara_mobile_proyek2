import 'package:flutter/material.dart';

/// Show a confirmed result on the app's messenger, not on the outgoing route.
void showActionFeedback(
  ScaffoldMessengerState messenger,
  String message, {
  bool Function()? stillRelevant,
}) {
  final binding = WidgetsBinding.instance;
  binding.addPostFrameCallback((_) {
    if (!messenger.mounted || !(stillRelevant?.call() ?? true)) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  });
  binding.ensureVisualUpdate();
}
