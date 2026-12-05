import 'dart:convert';

import 'package:mz_core/mz_core.dart';
import 'package:test/test.dart';

const _symbols = LogFormatterSymbols(
  vertical: '|',
  innerVertical: ':',
  stateStart: '',
);

List<String> _content(String output, {required bool description}) => output
    .split('\n')
    .where(
      (line) => description
          ? line.startsWith('|: ')
          : line.startsWith('|') && line.length > 1,
    )
    .map((line) => line.substring(description ? 3 : 1))
    .toList();

void main() {
  for (final width in [11, 25, 40]) {
    for (final text in [
      'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789' * 3,
      '🚀abé漢' * 23,
      'alpha beta ABCDEFGHIJKLMNOPQRSTUVWXYZ omega ' * 3,
    ]) {
      for (final description in [false, true]) {
        test('preserves group content: width=$width description=$description '
            'unicode=${text.contains('🚀')} words=${text.contains(' ')}', () {
          final formatter = LogFormatter(
            frameLength: width,
            symbols: _symbols,
            enableColors: false,
          );
          final group = LogGroup(
            id: 'wrap',
            title: description ? '' : text,
            description: description ? text : '',
          );
          final chunks = _content(
            formatter.formatGroup(group, []),
            description: description,
          );
          final whitespace = RegExp(r'\s+');
          expect(
            chunks.join().replaceAll(whitespace, ''),
            text.replaceAll(whitespace, ''),
          );
          for (final chunk in chunks) {
            expect(
              utf8.decode(utf8.encode(chunk)),
              chunk,
              reason: 'Wrapping must not split a Unicode scalar',
            );
          }
        });
      }
    }
  }

  test('rejects widths without usable text space before formatting', () {
    for (final width in [-1, 0, 1, 9, 10]) {
      expect(() => LogFormatter(frameLength: width), throwsArgumentError);
    }
  });

  test('frame width must fit custom progress symbols', () {
    expect(
      () => LogFormatter(
        frameLength: 11,
        symbols: const LogFormatterSymbols(stateStart: '123456'),
      ),
      throwsArgumentError,
    );
    expect(
      LogFormatter(
        frameLength: 12,
        symbols: const LogFormatterSymbols(stateStart: '123456'),
      ).frameLength,
      12,
    );
  });
}
