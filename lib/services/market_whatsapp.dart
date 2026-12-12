import 'package:url_launcher/url_launcher.dart';

Uri? marketWhatsAppUri(String? number, {String? message}) {
  final input = number?.trim();
  if (input == null || !RegExp(r'^\+?[0-9 ()-]+$').hasMatch(input)) {
    return null;
  }
  var digits = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('0')) digits = '62${digits.substring(1)}';
  if (!RegExp(r'^[1-9][0-9]{9,14}$').hasMatch(digits) ||
      (digits.startsWith('62') && digits[2] == '0')) {
    return null;
  }
  return Uri.https('wa.me', '/$digits', {'text': ?message});
}

Future<bool> openMarketWhatsApp(Uri uri) async {
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
