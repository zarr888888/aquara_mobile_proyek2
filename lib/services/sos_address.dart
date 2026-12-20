import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';

Future<List<Placemark>> sosDevicePlacemarks(LatLng position) =>
    placemarkFromCoordinates(position.latitude, position.longitude);

const sosLocationMaxLength = 500;

String? sosAddressFromPlacemarks(List<Placemark> placemarks) {
  for (final place in placemarks) {
    final seen = <String>{};
    final parts = <String>[];
    for (final value in [
      place.thoroughfare,
      place.subLocality,
      place.locality,
      place.subAdministrativeArea,
      place.administrativeArea,
    ]) {
      final part = value?.trim();
      if (part != null && part.isNotEmpty && seen.add(part.toLowerCase())) {
        parts.add(part);
      }
    }
    if (parts.isNotEmpty) {
      return String.fromCharCodes(
        parts.join(', ').runes.take(sosLocationMaxLength),
      ).trimRight();
    }
  }
  return null;
}
