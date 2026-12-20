import 'package:flutter/material.dart';

import '../services/api_result.dart';
import '../services/api_service.dart';
import '../services/session_service.dart';
import '../widgets/session_boundary.dart';

class InformasiPribadiScreen extends StatelessWidget {
  const InformasiPribadiScreen({super.key, this.api});

  final ApiService? api;

  @override
  Widget build(BuildContext context) {
    final service = api ?? ApiService();
    return SessionBoundary(
      api: service,
      builder: (_) => _InformasiPribadiContent(api: service),
    );
  }
}

class _InformasiPribadiContent extends StatefulWidget {
  const _InformasiPribadiContent({required this.api});

  final ApiService api;

  @override
  State<_InformasiPribadiContent> createState() => _InformasiPribadiState();
}

class _InformasiPribadiState extends State<_InformasiPribadiContent>
    with SessionOwnedState<_InformasiPribadiContent> {
  @override
  SessionService get stateSession => widget.api.session;

  late final Future<ApiResult<Object?>?> _profile = _load();

  Future<ApiResult<Object?>?> _load() async {
    final owner = await stateSession.snapshot();
    if (!sessionActive || !stateSession.owns(owner)) return null;
    final result = await widget.api.currentUser(expectedSession: owner);
    return sessionActive && stateSession.owns(owner) ? result : null;
  }

  String? _nonEmpty(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  @override
  Widget build(BuildContext context) {
    if (!sessionActive || !stateSession.hasSession) return const Scaffold();
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Informasi Pribadi')),
      backgroundColor: colors.surfaceContainerLow,
      body: FutureBuilder<ApiResult<Object?>?>(
        future: _profile,
        builder: (context, snapshot) {
          if (!sessionActive) return const SizedBox.shrink();
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snapshot.data;
          final data = result?.data;
          if (result?.isSuccess != true || data is! Map) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: const [
                Text(
                  'Informasi pribadi tidak dapat dimuat. '
                  'Silakan kembali dan buka halaman ini lagi.',
                ),
              ],
            );
          }
          final name = _nonEmpty(data['name']);
          final phone = _nonEmpty(data['phone']);
          final email = _nonEmpty(data['email']);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                margin: EdgeInsets.zero,
                color: colors.brightness == Brightness.dark
                    ? colors.surfaceContainer
                    : colors.surface,
                child: Column(
                  children: [
                    if (name != null)
                      _field(Icons.person_outline, 'Nama Lengkap', name),
                    // Historical Google accounts used a GL-prefixed dummy phone.
                    if (phone != null && !phone.toUpperCase().startsWith('GL'))
                      _field(Icons.phone_outlined, 'Nomor WhatsApp', phone),
                    // The server treats .invalid addresses as non-deliverable.
                    if (email != null &&
                        !email.toLowerCase().endsWith('.invalid'))
                      _field(Icons.email_outlined, 'Email', email),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _field(IconData icon, String label, String value) =>
      ListTile(leading: Icon(icon), title: Text(label), subtitle: Text(value));
}
