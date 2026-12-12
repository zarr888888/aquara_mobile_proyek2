import 'dart:convert';

String? mobilePasswordError(String value) {
  if (value.runes.length < 15) return 'Kata sandi minimal 15 karakter.';
  if (utf8.encode(value).length > 72 || value.contains('\u0000')) {
    return 'Kata sandi maksimal 72 byte dan tidak boleh berisi karakter NUL.';
  }
  return null;
}
