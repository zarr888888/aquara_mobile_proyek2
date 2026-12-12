import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'main.dart' show MyApp;

void main() {
  const apiUrl = String.fromEnvironment('SAMUDERA_API_URL');
  if (!kDebugMode || apiUrl != 'http://127.0.0.1:18746/api') {
    throw StateError('Gladi SOS hanya untuk debug dengan API demo lokal.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}