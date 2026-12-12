import 'dart:convert';

import 'package:aquara_mobile/models/pasar_item.dart';
import 'package:aquara_mobile/widgets/pasar_location.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

class _Tiles extends TileProvider {
  final _image = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
    ),
  );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _image;
}

void main() {
  testWidgets('choosing a pin requires confirmation and GPS is optional', (
    tester,
  ) async {
    LatLng? result;
    var gpsCalls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await Navigator.of(context).push(
                  MaterialPageRoute<LatLng>(
                    builder: (_) => PasarLocationPicker(
                      tileProvider: _Tiles(),
                      locate: () async {
                        gpsCalls++;
                        return const LatLng(-6.34, 108.33);
                      },
                    ),
                  ),
                );
              },
              child: const Text('Buka pemilih'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka pemilih'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Gunakan titik ini');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(gpsCalls, 0);
    expect(result, isNull);
    expect(find.byType(MarkerLayer), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    final directions = pasarDirections(result!);
    expect(directions.path, '/maps/dir/');
    expect(directions.queryParameters, {
      'api': '1',
      'destination': '${result!.latitude},${result!.longitude}',
    });
  });

  test('legacy or malformed location cannot create a route', () {
    expect(pasarItemPoint({'lokasi': 'Pamayahan'}), isNull);
    expect(
      pasarItemPoint({
        'sale_point': {'lat': -6.34},
      }),
      isNull,
    );
    expect(
      pasarItemPoint({
        'sale_point': {'lat': 91, 'lng': 108},
      }),
      isNull,
    );
  });
}
