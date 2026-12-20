/// The pagination envelope shared by Fisho submissions and usage history.
typedef AnalysisHistoryPage<T> = ({List<T> items, bool hasMore});

AnalysisHistoryPage<T> parseAnalysisHistoryPage<T>(
  Map envelope,
  T Function(Object?) parseItem,
) {
  final items = envelope['data'];
  final meta = envelope['meta'];
  if (items is! List || meta is! Map || meta['has_more'] is! bool) {
    throw const FormatException();
  }
  return (
    items: items.map(parseItem).toList(),
    hasMore: meta['has_more'] as bool,
  );
}
