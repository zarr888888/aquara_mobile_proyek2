import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/session_service.dart';
import 'session_boundary.dart';

/// Loads an SOS photo on demand for the active session only.
class SosEvidencePhoto extends StatefulWidget {
  const SosEvidencePhoto({
    super.key,
    required this.api,
    required this.report,
    this.event,
  });
  final ApiService api;
  final int report;
  final int? event;

  @override
  State<SosEvidencePhoto> createState() => _SosEvidencePhotoState();
}

class _SosEvidencePhotoState extends State<SosEvidencePhoto>
    with SessionOwnedState<SosEvidencePhoto> {
  @override
  SessionService get stateSession => widget.api.session;
  MemoryImage? _photo;
  bool _loading = false;
  String? _error;
  DateTime? _retryAt;
  Timer? _retryTimer;

  Future<void> _load() async {
    if (!sessionActive ||
        _loading ||
        (_retryAt?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final owner = await stateSession.snapshot();
    if (!sessionActive || !stateSession.owns(owner)) return;
    final event = widget.event;
    final result = event == null
        ? await widget.api.sosReportPhoto(widget.report, expectedSession: owner)
        : await widget.api.sosEvidence(
            widget.report,
            event,
            expectedSession: owner,
          );
    if (!sessionActive || !stateSession.owns(owner)) return;
    setState(() {
      _loading = false;
      final Uint8List? bytes = result.data;
      if (bytes != null) _photo = MemoryImage(bytes);
      if (result.failure != null) {
        _error = result.failure!.message;
        final wait = result.failure!.retryAfter;
        _retryAt = wait == null ? null : DateTime.now().add(wait);
        _retryTimer?.cancel();
        if (wait != null) {
          _retryTimer = Timer(wait, () => setState(() => _retryAt = null));
        }
      }
    });
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _photo?.evict();
    _photo = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!sessionActive) return const SizedBox.shrink();
    if (_photo != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image(
            image: _photo!,
            semanticLabel: widget.event == null
                ? 'Foto laporan SOS'
                : 'Foto tindak lanjut Dinas',
            width: double.infinity,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) =>
                const Text('Foto tidak dapat ditampilkan.'),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_error != null) Text(_error!),
        TextButton.icon(
          onPressed: _loading || _retryAt != null ? null : _load,
          icon: const Icon(Icons.photo_outlined),
          label: Text(
            _loading
                ? 'Memuat foto…'
                : widget.event == null
                ? 'Lihat foto laporan'
                : 'Lihat foto tindak lanjut',
          ),
        ),
      ],
    );
  }
}
