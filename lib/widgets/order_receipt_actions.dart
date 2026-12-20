import 'package:flutter/material.dart';

import '../models/order_receipt.dart';
import '../services/market_whatsapp.dart';
import '../services/api_service.dart';
import 'session_boundary.dart';
import 'thermal_print_screen.dart';

class OrderReceiptActions extends StatelessWidget {
  const OrderReceiptActions({
    super.key,
    required this.api,
    required this.receipt,
    required this.isBuyer,
    required this.enabled,
    this.sellerWhatsApp,
  });

  final ApiService api;
  final OrderReceipt receipt;
  final bool isBuyer, enabled;
  final String? sellerWhatsApp;

  @override
  Widget build(BuildContext context) {
    final revision = api.session.revision;
    bool active() => context.mounted && api.session.revision == revision;
    final uri = marketWhatsAppUri(
      sellerWhatsApp,
      message:
          'Halo, saya ingin membahas Pesanan ${receipt.kind} '
          '#${receipt.id} (${receipt.product}) di SAMUDERA.',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isBuyer) ...[
          const SizedBox(height: 12),
          Text(
            'Pembayaran di luar SAMUDERA',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Pembayaran dilakukan langsung kepada penjual di luar aplikasi. '
            'Hubungi penjual lewat WhatsApp untuk menyepakati pembayaran dan pengambilan atau pengiriman.',
          ),
          if (uri == null)
            const Text('WhatsApp penjual belum tersedia.')
          else
            OutlinedButton.icon(
              onPressed: !enabled
                  ? null
                  : () async {
                      if (!active()) return;
                      final opened = await openMarketWhatsApp(uri);
                      if (opened || !context.mounted || !active()) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Tidak dapat membuka WhatsApp.'),
                        ),
                      );
                    },
              icon: const Icon(Icons.chat_outlined),
              label: Text(
                receipt.paid
                    ? 'Hubungi Penjual via WhatsApp'
                    : 'Nego via WhatsApp',
              ),
            ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: !enabled
              ? null
              : () {
                  if (!active()) return;
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SessionBoundary(
                        api: api,
                        builder: (_) => api.session.revision == revision
                            ? ThermalPrintScreen(api: api, receipt: receipt)
                            : const SizedBox.shrink(),
                      ),
                    ),
                  );
                },
          icon: const Icon(Icons.print_outlined),
          label: const Text('Cetak Struk/Nota'),
        ),
      ],
    );
  }
}
