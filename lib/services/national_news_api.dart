import 'api_client.dart';
import 'api_result.dart';

Uri? _httpsUrl(Object? value) {
  if (value is! String ||
      value.length > 2048 ||
      RegExp(r'[\s\\]').hasMatch(value)) {
    return null;
  }
  final url = Uri.tryParse(value);
  return url != null &&
          url.scheme == 'https' &&
          url.hasAuthority &&
          RegExp(r'^(?:[a-z0-9-]+\.)+[a-z][a-z0-9-]*$').hasMatch(url.host) &&
          !url.authority.contains('@') &&
          url.port == 443 &&
          url.path.isNotEmpty &&
          url.path != '/'
      ? url
      : null;
}

class NationalNewsArticle {
  NationalNewsArticle.fromJson(Map<String, dynamic> json)
    : title = _text(json['title']),
      publisher = _text(json['publisher']),
      publishedAt = _date(json['published_at']),
      articleUrl =
          _httpsUrl(json['article_url']) ??
          (throw const FormatException('Invalid article URL')),
      imageUrl = _httpsUrl(json['image_url']);

  final String title;
  final String publisher;
  final DateTime? publishedAt;
  final Uri articleUrl;
  final Uri? imageUrl;
  bool get viaGoogleNews => articleUrl.host == 'news.google.com';
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) throw const FormatException();
  return value.trim();
}

DateTime? _date(Object? value) {
  if (value == null) return null;
  return DateTime.tryParse(_text(value)) ?? (throw const FormatException());
}

class NationalNewsSnapshot {
  NationalNewsSnapshot._(this.articles, this.lastSyncedAt, this.isStale);

  factory NationalNewsSnapshot.parse(Object? payload) {
    if (payload is! Map<String, dynamic> ||
        payload['success'] != true ||
        payload['data'] is! List ||
        payload['meta'] is! Map<String, dynamic>) {
      throw const FormatException();
    }
    final meta = payload['meta'] as Map<String, dynamic>;
    final rows = payload['data'] as List;
    final last = _date(meta['last_synced_at']);
    final stale = meta['is_stale'];
    if (stale is! bool ||
        rows.isEmpty != (last == null) ||
        (stale && last == null)) {
      throw const FormatException();
    }
    final articles = rows.map((row) {
      if (row is! Map<String, dynamic>) throw const FormatException();
      return NationalNewsArticle.fromJson(row);
    });
    return NationalNewsSnapshot._(List.unmodifiable(articles), last, stale);
  }

  final List<NationalNewsArticle> articles;
  final DateTime? lastSyncedAt;
  final bool isStale;
}

Future<ApiResult<NationalNewsSnapshot>> fetchNationalNews(
  ApiClient client,
) async {
  final result = await client.get(
    'info/national-news',
    access: ApiAccess.public,
  );
  if (!result.isSuccess) {
    return ApiResult.failure(result.failure!, statusCode: result.statusCode);
  }
  try {
    return ApiResult.success(
      data: NationalNewsSnapshot.parse(result.data),
      statusCode: result.statusCode,
    );
  } on FormatException {
    return ApiResult.failure(
      ApiFailure(
        kind: ApiErrorKind.invalidResponse,
        message: 'Format berita tidak valid.',
      ),
      statusCode: result.statusCode,
    );
  }
}
