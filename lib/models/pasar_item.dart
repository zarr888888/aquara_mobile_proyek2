import 'package:latlong2/latlong.dart';

import 'reference_data.dart';
import 'profile_summary.dart';

const pasarCategories = ['tawar', 'laut', 'olahan'];
const pasarSaleTypes = ['eceran', 'grosir'];
const pasarTitle = 'Pasar Produk';
const pasarSellTitle = 'Jual Hasil Produk';
const pasarNameLabel = 'Nama Ikan/Olahan/Barang';

LatLng? pasarPoint(Object? latitude, Object? longitude) {
  if (latitude is! num ||
      longitude is! num ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180) {
    return null;
  }
  return LatLng(latitude.toDouble(), longitude.toDouble());
}

LatLng? pasarItemPoint(Map item) {
  final point = item['sale_point'];
  return point is Map ? pasarPoint(point['lat'], point['lng']) : null;
}

Uri pasarDirections(LatLng point) => Uri.https('www.google.com', '/maps/dir/', {
  'api': '1',
  'destination': '${point.latitude},${point.longitude}',
});

int? pasarInteger(Object? value) {
  if (value is int) return value >= 0 && value <= 999999999 ? value : null;
  if (value is String && RegExp(r'^[0-9]+$').hasMatch(value)) {
    final parsed = int.tryParse(value);
    return parsed != null && parsed <= 999999999 ? parsed : null;
  }
  return null;
}

String? pasarNumberError(String? value, {bool optional = false}) {
  if (optional && (value == null || value.isEmpty)) return null;
  return pasarInteger(value) == null
      ? 'Gunakan bilangan bulat 0–999999999 tanpa titik atau koma.'
      : null;
}

String? pasarTextError(String? value, int maximum) =>
    value == null || value.trim().isEmpty
    ? 'Bagian ini wajib diisi.'
    : value.runes.length > maximum
    ? 'Maksimal $maximum karakter.'
    : null;

String? pasarImage(Object? value) => referenceImage({'image': value});

bool ownsPasar(Map item, String? userId) {
  final id = int.tryParse(userId ?? '');
  return id != null && id > 0 && item['user_id'] == id;
}

bool canPreOrderPasar(Map item, String? userId) {
  final buyer = int.tryParse(userId ?? '');
  final seller = item['user_id'];
  return item['tipe_penjualan'] == 'grosir' &&
      buyer != null &&
      buyer > 0 &&
      seller is int &&
      seller > 0 &&
      seller != buyer;
}

/// Keep only product fields and the seller's presentation name, not contacts
/// from the user relation. Unknown optional legacy values remain unknown.
Map<String, dynamic> parsePasarItem(Object? raw, {bool visitor = false}) {
  if (raw is! Map || raw['id'] is! int || (raw['id'] as int) <= 0) {
    throw const FormatException();
  }
  final result = <String, dynamic>{'id': raw['id']};
  for (final key in [
    'nama_ikan',
    'deskripsi',
    if (!visitor) 'nomor_wa',
    'lokasi',
  ]) {
    if (raw[key] is! String) throw const FormatException();
    result[key] = raw[key];
  }
  final price = pasarInteger(raw['harga']);
  if (price == null) throw const FormatException();
  result['harga'] = price;
  final point = pasarItemPoint(raw);
  result['sale_point'] = point == null
      ? null
      : Map.unmodifiable({'lat': point.latitude, 'lng': point.longitude});
  result['satuan_jual'] =
      const ['kg', 'ekor', 'kemasan'].contains(raw['satuan_jual'])
      ? raw['satuan_jual']
      : null;
  result['stok'] = pasarInteger(raw['stok']);
  result['user_id'] = raw['user_id'] is int && raw['user_id'] > 0
      ? raw['user_id']
      : null;
  for (final key in ['kategori', 'tipe_penjualan']) {
    result[key] = raw[key] is String ? raw[key] : null;
  }
  result['foto'] = raw['foto'] is String ? raw['foto'] : null;
  for (final key in ['created_at', 'updated_at']) {
    final value = raw[key];
    result[key] = value is String && DateTime.tryParse(value) != null
        ? value
        : null;
  }
  final user = raw['user'];
  result['profile'] = profileRelation(user, raw['user_id']);
  result['user'] = user is Map && user['name'] is String
      ? {'name': user['name']}
      : null;
  return Map.unmodifiable(result);
}
