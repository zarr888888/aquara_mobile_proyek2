import 'package:aquara_mobile/screens/pengaturan_screen.dart';
import 'package:aquara_mobile/screens/otp_screen.dart';
import 'package:aquara_mobile/services/session_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('account settings open without sending OTP or deleting', (
    tester,
  ) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      'samudera.sanctum_token.v1': 'widget-test-session',
    });
    await SessionService.instance.saveIfCurrent(
      'widget-test-session',
      user: {'id': 1, 'name': 'Dummy'},
    );
    await tester.pumpWidget(const MaterialApp(home: PengaturanScreen()));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('Informasi Pribadi')).dy,
      lessThan(tester.getTopLeft(find.text('Ubah Email / Nomor HP')).dy),
    );

    await tester.tap(find.text('Ubah Kata Sandi'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Kata sandi baru minimal 15 karakter. Gunakan frasa sandi yang panjang dan unik.',
      ),
      findsOneWidget,
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'lama!');
    await tester.enterText(fields.at(1), 'muara pagi bir');
    await tester.enterText(fields.at(2), 'muara pagi bir');
    final save = find.text('SIMPAN KATA SANDI');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Kata sandi minimal 15 karakter.'), findsOneWidget);
    expect(find.text('Kata sandi lama wajib diisi'), findsNothing);
    final newPassword = tester.widget<TextFormField>(fields.at(1));
    expect(newPassword.validator!('muara pagi biru'), isNull);
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    for (final channel in ['Email', 'WhatsApp']) {
      await tester.tap(find.text('Ubah Email / Nomor HP'));
      await tester.pumpAndSettle();
      expect(find.text('Ubah kontak'), findsOneWidget);
      if (channel == 'Email') {
        await tester.tap(find.text('WhatsApp'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Email').last);
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.byType(TextFormField),
        channel == 'Email' ? 'new@example.test' : '081234567890',
      );
      await tester.tap(find.text('Lanjut verifikasi'));
      await tester.pumpAndSettle();
      expect(find.text('Verifikasi OTP'), findsOneWidget);
      expect(
        tester.widget<OtpScreen>(find.byType(OtpScreen)).method,
        channel == 'Email' ? 'email' : 'wa',
      );
      expect(find.text('Kirim OTP'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Hapus Akun'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Akun Anda di SAMUDERA akan dihapus setelah verifikasi OTP. '
        'Anda akan kehilangan akses ke profil dan layanan perikanan & '
        'kelautan yang terkait dengan akun ini. Apakah Anda ingin melanjutkan?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Batal'));
    await tester.pumpAndSettle();
    expect(find.text('Verifikasi OTP'), findsNothing);
    expect(find.text('Pengaturan'), findsOneWidget);
    await tester.tap(find.text('Hapus Akun'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya, Hapus'));
    await tester.pumpAndSettle();
    expect(find.text('Verifikasi OTP'), findsOneWidget);
    expect(find.text('Kirim OTP'), findsOneWidget);
    expect(SessionService.instance.hasSession, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
