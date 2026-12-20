import '../widgets/samudera_theme.dart';
import '../widgets/session_boundary.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'ganti_password_screen.dart';
import 'informasi_pribadi_screen.dart';
import 'ubah_kontak_screen.dart';
import 'otp_screen.dart';

import 'bantuan_screen.dart';
import 'syarat_ketentuan_screen.dart';
import 'tentang_aquara_screen.dart';
import '../widgets/app_version_label.dart';

class PengaturanScreen extends StatelessWidget {
  const PengaturanScreen({super.key});

  @override
  Widget build(BuildContext context) => SessionBoundary(
    private: false,
    builder: (_) => const _PengaturanScreenContent(),
  );
}

class _PengaturanScreenContent extends StatefulWidget {
  const _PengaturanScreenContent();

  @override
  State<_PengaturanScreenContent> createState() => _PengaturanScreenState();
}

class _PengaturanScreenState extends State<_PengaturanScreenContent>
    with SessionOwnedState<_PengaturanScreenContent> {
  ColorScheme get _colors => Theme.of(context).colorScheme;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _colors.surfaceContainerLow,
      appBar: AppBar(
        title: const Text('Pengaturan'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // KELOMPOK 1: AKUN & KEAMANAN
          _buildSectionHeader("Akun & Keamanan"),
          _buildSettingsCard([
            if (stateSession.hasSession) ...[
              _buildListTile(
                Icons.person_outline,
                'Informasi Pribadi',
                onTap: () {
                  if (!sessionActive || !stateSession.hasSession) return;
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const InformasiPribadiScreen(),
                    ),
                  );
                },
              ),
              _buildDivider(),
            ],
            _buildListTile(
              Icons.email_outlined,
              "Ubah Email / Nomor HP",
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const UbahKontakScreen(),
                  ),
                );
              },
            ),
            _buildDivider(),
            _buildListTile(
              Icons.lock_outline,
              "Ubah Kata Sandi",
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const GantiPasswordScreen(),
                  ),
                );
              },
            ),
            _buildDivider(),
            _buildListTile(
              Icons.delete_outline,
              "Hapus Akun",
              color: SamuderaColors.orange,
              onTap: () {
                showDialog(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: Text(
                      "Hapus Akun Permanen?",
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.bold,
                        color: SamuderaColors.orange,
                      ),
                    ),
                    content: Text(
                      'Akun Anda di SAMUDERA akan dihapus setelah verifikasi OTP. '
                      'Anda akan kehilangan akses ke profil dan layanan perikanan & '
                      'kelautan yang terkait dengan akun ini. Apakah Anda ingin melanjutkan?',
                      style: GoogleFonts.poppins(),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text("Batal"),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _openDeleteOtp(context);
                        },
                        child: const Text(
                          "Ya, Hapus",
                          style: TextStyle(
                            color: SamuderaColors.orange,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ]),

          const SizedBox(height: 25),

          // KELOMPOK 2: PREFERENSI APLIKASI
          _buildSectionHeader("Preferensi Aplikasi"),
          _buildSettingsCard([
            ValueListenableBuilder<ThemeMode>(
              valueListenable: themeNotifier,
              builder: (context, mode, _) => SwitchListTile(
                key: const Key('settings-dark-mode'),
                secondary: Icon(
                  Icons.dark_mode_outlined,
                  color: _colors.onSurfaceVariant,
                ),
                title: Text(
                  "Mode Gelap (Dark Mode)",
                  style: GoogleFonts.poppins(fontSize: 14),
                ),
                value: mode == ThemeMode.dark,
                onChanged: (value) async {
                  final saved = await setSamuderaDarkMode(value);
                  if (!saved && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Pilihan tema tidak dapat disimpan.'),
                      ),
                    );
                  }
                },
              ),
            ),
            _buildDivider(),
            const ListTile(
              leading: Icon(Icons.notifications_outlined),
              title: Text('Notifikasi SAMUDERA'),
              subtitle: Text('Buka ikon lonceng di Beranda setelah login.'),
            ),
          ]),

          const SizedBox(height: 25),

          // KELOMPOK 3: BANTUAN & INFORMASI
          _buildSectionHeader("Bantuan & Informasi"),
          _buildSettingsCard([
            _buildListTile(
              Icons.help_outline,
              "Pusat Bantuan / FAQ",
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const BantuanScreen(),
                  ),
                );
              },
            ),
            _buildDivider(),
            _buildListTile(
              Icons.description_outlined,
              "Syarat & Ketentuan",
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const SyaratKetentuanScreen(),
                  ),
                );
              },
            ),
            _buildDivider(),
            _buildListTile(
              Icons.info_outline,
              "Tentang SAMUDERA",
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const TentangAquaraScreen(),
                  ),
                );
              },
            ),
          ]),

          const SizedBox(height: 30),
          Center(
            child: Column(
              children: [
                Text(
                  'SAMUDERA',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: _colors.onSurfaceVariant,
                  ),
                ),
                AppVersionLabel(
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: _colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 5),
      child: Text(
        title,
        style: GoogleFonts.poppins(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: _colors.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildSettingsCard(List<Widget> children) {
    return Material(
      color: _colors.brightness == Brightness.dark
          ? _colors.surfaceContainer
          : _colors.surface,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _buildListTile(
    IconData icon,
    String title, {
    Color? color,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: color ?? _colors.onSurface),
      title: Text(
        title,
        style: GoogleFonts.poppins(
          fontSize: 14,
          color: color ?? _colors.onSurface,
        ),
      ),
      trailing: Icon(
        Icons.arrow_forward_ios,
        size: 14,
        color: _colors.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 50,
      endIndent: 20,
      color: _colors.outlineVariant.withValues(alpha: .12),
    );
  }

  void _openDeleteOtp(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const OtpScreen(
          identifier: '',
          purpose: OtpPurpose.delete,
          method: 'wa',
        ),
      ),
    );
  }
}
