import 'package:aquara_mobile/services/analysis_history_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('maps items in their original order and retains pagination', () {
    final page = parseAnalysisHistoryPage({
      'data': ['2', '1'],
      'meta': {'has_more': true},
    }, (item) => int.parse(item as String));

    expect(page.items, [2, 1]);
    expect(page.hasMore, isTrue);
  });

  test('accepts a valid empty page', () {
    final page = parseAnalysisHistoryPage({
      'data': [],
      'meta': {'has_more': false},
    }, (_) => throw StateError('Empty pages must not parse any items'));

    expect(page.items, isEmpty);
    expect(page.hasMore, isFalse);
  });

  test('rejects an invalid list, metadata or pagination flag', () {
    for (final envelope in [
      {
        'meta': {'has_more': true},
      },
      {
        'data': {},
        'meta': {'has_more': true},
      },
      {'data': []},
      {
        'data': [],
        'meta': {'has_more': 'true'},
      },
    ]) {
      expect(
        () => parseAnalysisHistoryPage(envelope, (item) => item),
        throwsFormatException,
      );
    }
  });

  test('retains strict item validation', () {
    expect(
      () => parseAnalysisHistoryPage({
        'data': ['1', 'invalid'],
        'meta': {'has_more': false},
      }, (item) => int.parse(item as String)),
      throwsFormatException,
    );
  });
}
