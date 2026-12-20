import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/market_order.dart';

const marketOrderContactNotice =
    'Nama dan nomor WhatsApp akun Anda (jika tersedia) ditampilkan kepada penjual untuk menindaklanjuti pesanan ini.';

Future<bool> confirmMarketPayment(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tandai sudah dibayar?'),
        content: const Text(
          'Lanjutkan jika pembayaran sudah Anda terima penuh. '
          'Pesanan ini akan masuk ke bagian Selesai.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ya, sudah dibayar'),
          ),
        ],
      ),
    ) ??
    false;

class MarketBuyerInfo extends StatelessWidget {
  const MarketBuyerInfo({
    super.key,
    required this.isSeller,
    required this.wholesale,
    this.buyer,
    this.contactAction = false,
  });

  final bool isSeller, wholesale, contactAction;
  final MarketBuyer? buyer;

  Future<void> _contact(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The device may not have an app to open the link.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tidak dapat membuka WhatsApp.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!isSeller) {
      return Text(
        wholesale
            ? 'Anda mengajukan pre-order ini.'
            : 'Anda memesan produk ini.',
      );
    }
    final uri = buyer?.whatsappUri;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pembeli: ${buyer?.name ?? 'Nama tidak tersedia'}'),
        Text('WhatsApp pembeli: ${buyer?.whatsapp ?? 'Belum tersedia'}'),
        if (contactAction && uri != null)
          TextButton.icon(
            onPressed: () => _contact(context, uri),
            icon: const Icon(Icons.chat_outlined),
            label: const Text('Hubungi pembeli'),
          ),
      ],
    );
  }
}
