import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../widgets/session_boundary.dart';
import '../widgets/visitor_access.dart';
import 'pre_order_screen.dart';
import 'retail_screen.dart';

class PesananScreen extends StatelessWidget {
  const PesananScreen({super.key, required this.api});

  final ApiService api;

  @override
  Widget build(BuildContext context) => SessionBoundary(
    api: api,
    private: false,
    builder: (context) {
      final revision = api.session.revision;
      void openHistory(Widget page) {
        if (!context.mounted ||
            api.session.revision != revision ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        VisitorAccess.open(context, api, page);
      }

      return Scaffold(
        appBar: AppBar(title: const Text('Pesanan')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  title: const Text('Pesanan Grosir'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openHistory(
                    PreOrderScreen(api: api, view: PreOrderView.history),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  title: const Text('Pesanan Eceran'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openHistory(RetailScreen(api: api)),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
