/// Mirrors the API's WhatsApp input syntax. Laravel still owns contact lookup,
/// uniqueness, channel verification and delivery policy.
String? normalizeWhatsAppNumber(String input) {
  if (input.trim().length > 32) return null;
  var number = input.trim().replaceAll(RegExp(r'[ ()-]'), '');
  if (number.startsWith('0')) {
    number = '+62${number.substring(1)}';
  } else if (number.startsWith('62')) {
    number = '+$number';
  }
  if (!RegExp(r'^\+[1-9][0-9]{9,14}$').hasMatch(number) ||
      (number.startsWith('+62') &&
          !RegExp(r'^\+628[1-9][0-9]{6,9}$').hasMatch(number))) {
    return null;
  }
  return number;
}
