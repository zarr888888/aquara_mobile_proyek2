import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'tpi_map.dart';

const _label = 'Lokasi Penjualan Produk';

/// A map pin replaces text entry. Legacy names remain visible until replaced.
class PasarLocationField extends StatelessWidget {
  const PasarLocationField({
    super.key,
    this.point,
    this.legacyLocation,
    this.error,
    required this.enabled,
    required this.onChanged,
  });

  final LatLng? point;
  final String? legacyLocation, error;
  final bool enabled;
  final ValueChanged<LatLng> onChanged;

  @override
  Widget build(BuildContext context) => FormField<LatLng>(
    initialValue: point,
    validator: (value) => value == null && (legacyLocation?.isEmpty ?? true)
        ? 'Pilih titik lokasi penjualan.'
        : null,
    builder: (field) {
      final selected = field.value;
      return InputDecorator(
        decoration: InputDecoration(
          labelText: _label,
          border: const OutlineInputBorder(),
          errorText: field.errorText ?? error,
          errorMaxLines: 3,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selected != null)
              Text(
                'Titik dipilih: ${selected.latitude.toStringAsFixed(5)}, '
                '${selected.longitude.toStringAsFixed(5)}',
              )
            else if (legacyLocation?.isNotEmpty ?? false)
              Text(
                'Lokasi lama: $legacyLocation. Pilih titik untuk menambah rute.',
              ),
            OutlinedButton.icon(
              onPressed: !enabled
                  ? null
                  : () async {
                      final pick = await Navigator.of(field.context)
                          .push<LatLng>(
                            MaterialPageRoute(
                              builder: (_) =>
                                  PasarLocationPicker(initial: selected),
                            ),
                          );
                      if (!field.mounted || pick == null) return;
                      field.didChange(pick);
                      onChanged(pick);
                    },
              icon: const Icon(Icons.place_outlined),
              label: Text(
                selected == null ? 'Pilih di peta' : 'Ubah titik di peta',
              ),
            ),
          ],
        ),
      );
    },
  );
}

class PasarLocationPicker extends StatefulWidget {
  const PasarLocationPicker({
    super.key,
    this.initial,
    this.locate = foregroundPosition,
    this.tileProvider,
  });

  final LatLng? initial;
  final Future<LatLng> Function() locate;
  final TileProvider? tileProvider;

  @override
  State<PasarLocationPicker> createState() => _PasarLocationPickerState();
}

class _PasarLocationPickerState extends State<PasarLocationPicker> {
  final _map = MapController();
  late LatLng? _point = widget.initial;
  bool _locating = false, _tileError = false;
  int _tileAttempt = 0;
  int _selection = 0;

  Future<void> _locate() async {
    final selection = _selection;
    setState(() => _locating = true);
    try {
      final location = await widget.locate();
      if (!mounted || _selection != selection) return;
      _map.move(location, 16);
      setState(() => _point = location);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is LocationNotice ? e.message : 'Lokasi belum ditemukan.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(_label)),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Ketuk tempat penjualan di peta. Pembeli akan melihat titik yang Anda pilih.',
            ),
          ),
          TextButton.icon(
            onPressed: _locating ? null : _locate,
            icon: const Icon(Icons.my_location),
            label: Text(_locating ? 'Mencari lokasi…' : 'Gunakan lokasi saya'),
          ),
          if (_tileError)
            TextButton(
              onPressed: () => setState(() {
                _tileError = false;
                _tileAttempt++;
              }),
              child: const Text('Peta gagal dimuat · Coba lagi'),
            ),
          Expanded(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: widget.initial ?? const LatLng(-6.43, 108.18),
                initialZoom: widget.initial == null ? 11 : 16,
                minZoom: 3,
                maxZoom: 19,
                onTap: (_, point) => setState(() {
                  _selection++;
                  _point = point;
                }),
              ),
              children: [
                TileLayer(
                  key: ValueKey(_tileAttempt),
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.aquara.app.aquara_mobile',
                  tileProvider: widget.tileProvider,
                  evictErrorTileStrategy: EvictErrorTileStrategy.dispose,
                  errorTileCallback: (_, _, _) {
                    if (_tileError) return;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !_tileError) {
                        setState(() => _tileError = true);
                      }
                    });
                  },
                ),
                if (_point case final point?)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: point,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_pin,
                          color: Colors.red,
                          semanticLabel: 'Titik lokasi penjualan',
                          size: 38,
                        ),
                      ),
                    ],
                  ),
                SimpleAttributionWidget(
                  source: const Text('OpenStreetMap contributors'),
                  onTap: () => launchUrl(
                    Uri.https('www.openstreetmap.org', '/copyright'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: FilledButton(
              onPressed: _point == null
                  ? null
                  : () => Navigator.of(context).pop(_point),
              child: const Text('Gunakan titik ini'),
            ),
          ),
        ],
      ),
    ),
  );
}
