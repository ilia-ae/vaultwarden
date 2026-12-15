import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// The fingerprint phrase, word by word, always in the phrase's own
/// left-to-right order (the other device shows it that way, in every
/// language). Neutral: the accent colour is kept for the Approve button.
///
/// How it is laid out is the style's [AppComponents.phrase]:
///
/// * [PhraseLayout.tiles] — the request card's Footnote chips; in the
///   Verify pane ([FingerprintPhrase.hero]) numbered tiles, two per row
///   (more per row in the [dense] stacked pane, as many as fit evenly);
/// * [PhraseLayout.list] — one word per row, numbered 01–05;
/// * [PhraseLayout.sentence] — the words as one line of text.
///
/// The hero sizes are scaled by the text scaler like any text; a word that
/// would not fit its tile is scaled down, never cut.
class FingerprintPhrase extends StatelessWidget {
  final String phrase;

  /// The Verify pane's large phrase rather than the card's chips.
  final bool hero;

  /// The hero's font size; null = [AppTypography.phraseTile].
  final double? fontSize;

  /// The stacked Verify pane, which must show the whole phrase above the
  /// fold: tighter tiles, as many per row as fit.
  final bool dense;

  /// What assistive technology announces before the words (where the
  /// visible "Fingerprint phrase:" label is left out).
  final String? semanticsLabel;

  const FingerprintPhrase({super.key, required this.phrase})
      : hero = false,
        fontSize = null,
        dense = false,
        semanticsLabel = null;

  const FingerprintPhrase.hero({
    super.key,
    required this.phrase,
    this.fontSize,
    this.dense = false,
    this.semanticsLabel,
  }) : hero = true;

  /// Tests find each word by this key (`fingerprint_tile_<i>`), in every
  /// layout.
  static Key tileKey(int index) => ValueKey('fingerprint_tile_$index');

  /// The number column of the list layout's row [index].
  static Key numberKey(int index) => ValueKey('fingerprint_number_$index');

  /// The words of the hero grid per row at most (the roomy pane).
  static const int roomyColumns = 2;

  @override
  Widget build(BuildContext context) {
    final words = phrase.split('-');
    final t = AppTokens.of(context);
    final layout = t.components.phrase;
    final Widget body;
    if (hero) {
      final size = fontSize ?? t.text.phraseTile;
      body = switch (layout) {
        PhraseLayout.tiles => _Grid(words: words, size: size, dense: dense),
        PhraseLayout.list => _list(context, t, words, size),
        PhraseLayout.sentence => _sentence(context, t, words, size),
      };
      return Semantics(
        identifier: 'fingerprint_phrase',
        container: true,
        label: semanticsLabel,
        // The phrase is compared word by word with the other device's
        // screen, which shows it left to right.
        child: Directionality(textDirection: TextDirection.ltr, child: body),
      );
    }
    body = switch (layout) {
      PhraseLayout.tiles => _chips(context, t, words),
      PhraseLayout.list => _list(context, t, words, t.text.footnote),
      PhraseLayout.sentence => _sentence(context, t, words, t.text.callout),
    };
    return Directionality(textDirection: TextDirection.ltr, child: body);
  }

  /// The request card's chips (Night Glass's look on phones).
  Widget _chips(BuildContext context, AppTokens t, List<String> words) {
    final cs = Theme.of(context).colorScheme;
    // In a right-to-left layout the chips still line up on the start side.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Wrap(
      spacing: t.density.phraseChipGap,
      runSpacing: t.density.phraseChipGap,
      alignment: rtl ? WrapAlignment.end : WrapAlignment.start,
      children: [
        for (var i = 0; i < words.length; i++)
          Container(
            key: tileKey(i),
            padding: t.density.phraseChipPadding,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(t.shapes.chip),
            ),
            child: Text(
              words[i],
              style: t.text.weighted(TextStyle(
                fontSize: t.text.footnote,
                fontFamily: t.text.mono,
                fontFamilyFallback: t.text.monoFallback,
                color: cs.onSurface,
              )),
            ),
          ),
      ],
    );
  }

  /// One word per row, numbered 01–05, rows parted by hairlines.
  Widget _list(
      BuildContext context, AppTokens t, List<String> words, double size) {
    final cs = Theme.of(context).colorScheme;
    final number = t.text.weighted(TextStyle(
      fontSize: math.max(t.text.caption1, size * 0.55),
      fontFamily: t.text.mono,
      fontFamilyFallback: t.text.monoFallback,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: cs.onSurfaceVariant,
    ));
    final word = t.text.monoStyle(size: size, color: cs.onSurface);
    Widget row(int i, {required bool first}) =>
        _listRow(t, words, i, number, word, first: first);
    Widget column(int from, int to) => Column(
          // Rows across the whole width, so their hairlines are.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = from; i < to; i++) row(i, first: i == from),
          ],
        );
    // Above the fold of the stacked layout (dense): two columns, still
    // read down — 01–03, then 04–05.
    if (hero && dense && words.length > 3) {
      final split = (words.length + 1) ~/ 2;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(0, split)),
          SizedBox(width: t.density.phraseTileGap * 3),
          Expanded(child: column(split, words.length)),
        ],
      );
    }
    return column(0, words.length);
  }

  /// [_list]'s row [i]: its number and word, a hairline above unless it is
  /// the [first] of its column.
  Widget _listRow(
      AppTokens t, List<String> words, int i, TextStyle number, TextStyle word,
      {required bool first}) {
    return Container(
      key: tileKey(i),
      padding: EdgeInsets.symmetric(vertical: hero && !dense ? 8 : 3),
      decoration: BoxDecoration(
        border:
            first ? null : Border(top: BorderSide(color: t.palette.hairline)),
      ),
      // The number in a fixed column of its own at the start, the word
      // beside it, in every language: the phrase reads left to right (see
      // [build]), and right-aligned rows would leave the numbers ragged.
      child: Builder(builder: (context) {
        final digits = TextPainter(
          text: TextSpan(text: '00', style: number),
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        // A hair of slack: the column never wraps its two digits.
        final column = digits.width.ceilToDouble() + 1;
        digits.dispose();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(
              key: numberKey(i),
              width: column,
              child: ExcludeSemantics(
                child: Text(
                  (i + 1).toString().padLeft(2, '0'),
                  style: number,
                  maxLines: 1,
                  softWrap: false,
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
            SizedBox(width: t.density.phraseChipGap * 2),
            Expanded(
              child: Text(
                words[i],
                style: word,
                textDirection: TextDirection.ltr,
              ),
            ),
          ],
        );
      }),
    );
  }

  /// The words as one sentence, in the mono face, in a tinted box.
  Widget _sentence(
      BuildContext context, AppTokens t, List<String> words, double size) {
    final cs = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      // The whole width, like the tiles and the list (mockup C).
      width: double.infinity,
      padding: hero ? t.density.paneTilePadding : t.density.noticePadding,
      decoration: ShapeDecoration(
        color: cs.surfaceContainerHighest,
        shape: t.shapes.rounded(t.shapes.control),
      ),
      // On one line when it fits; otherwise over as few lines as fit,
      // the words shared out evenly (3 + 2) and never one alone on the
      // last line.
      child: LayoutBuilder(builder: (context, box) {
        final style = t.text
            .monoStyle(size: size, color: cs.onSurface)
            .copyWith(height: 1.35);
        final scaler = MediaQuery.textScalerOf(context);
        bool fits(String line) {
          final painter = TextPainter(
            text: TextSpan(text: line, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout(maxWidth: box.maxWidth);
          final ok = !painter.didExceedMaxLines;
          painter.dispose();
          return ok;
        }

        final breaks = balancedLines(words, fits);
        return Text.rich(
          TextSpan(children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(
                text: i == 0
                    ? words[i]
                    : breaks.contains(i)
                        ? '\n${words[i]}'
                        : ' ${words[i]}',
              ),
          ]),
          key: tileKey(0),
          textAlign: rtl ? TextAlign.end : TextAlign.start,
          style: style,
        );
      }),
    );
  }
}

/// The Verify pane's numbered tiles ([PhraseLayout.tiles]): an even grid,
/// [FingerprintPhrase.roomyColumns] per row in the roomy pane, as many as
/// fit (rows of equal count) in the dense one; one per row when even two
/// would squeeze the longest word.
class _Grid extends StatelessWidget {
  const _Grid({required this.words, required this.size, required this.dense});

  /// A row of tiles may shrink its words down to this share of their size
  /// before it takes fewer tiles per row.
  static const double _minScale = 0.55;

  final List<String> words;
  final double size;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final cs = Theme.of(context).colorScheme;
    final number = t.text.weighted(TextStyle(
      fontSize: t.text.caption1,
      fontFamily: t.text.mono,
      fontFamilyFallback: t.text.monoFallback,
      fontFeatures: const [FontFeature.tabularFigures()],
      color: cs.onSurfaceVariant,
      fontWeight: t.text.medium,
    ));
    final word = t.text.monoStyle(size: size, color: cs.onSurface).copyWith(
        height: 1.2, fontFeatures: const [FontFeature.tabularFigures()]);
    final padding =
        dense ? t.density.paneTilePaddingDense : t.density.paneTilePadding;
    final gap = t.density.phraseTileGap;
    return LayoutBuilder(builder: (context, box) {
      final scaler = MediaQuery.textScalerOf(context);
      double widthOf(String text, TextStyle style) {
        final p = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final w = p.width;
        p.dispose();
        return w;
      }

      final n = words.length;
      final label = widthOf('$n ', number);
      final widest = words.map((w) => widthOf(w, word)).reduce(math.max);
      final fixed = padding.horizontal + label + 1;
      // The most columns (up to maxColumns) where the longest word fits at
      // [_minScale] of its size or more; every word then takes the same
      // size, so no tile looks shouted or whispered.
      final maxColumns = dense ? n : FingerprintPhrase.roomyColumns;
      var columns = 1;
      var scale = 1.0;
      for (var c = maxColumns; c >= 1; c--) {
        final room = (box.maxWidth - gap * (c - 1)) / c - fixed;
        final fit = room <= 0 ? 0.0 : math.min(1.0, room / widest);
        if (fit >= _minScale || c == 1) {
          columns = c;
          scale = c == 1 ? 1.0 : fit;
          break;
        }
      }
      // Rows of equal count: 5 words in 3 + 2, not 4 + 1.
      final rows = (n / columns).ceil();
      columns = (n / rows).ceil();
      final wordStyle = scale == 1
          ? word
          : word.copyWith(fontSize: (word.fontSize ?? size) * scale);

      Widget tile(int i) => Container(
            key: FingerprintPhrase.tileKey(i),
            padding: padding,
            decoration: ShapeDecoration(
              // Opaque: content, never glass.
              color: t.palette.cardOpaque,
              shape: t.shapes.rounded(
                t.shapes.tile,
                side: BorderSide(color: t.palette.hairline),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${i + 1} ', style: number),
                  TextSpan(text: words[i], style: wordStyle),
                ]),
                maxLines: 1,
                softWrap: false,
                // The numbers are for the eye; the words are read.
                semanticsLabel: words[i],
              ),
            ),
          );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < rows; r++) ...[
            if (r > 0) SizedBox(height: gap),
            // The tiles of a row are equally tall.
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < columns; c++) ...[
                    if (c > 0) SizedBox(width: gap),
                    Expanded(
                      child: r * columns + c < n
                          ? tile(r * columns + c)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    });
  }
}

/// Where [words] break into lines (the indexes that start a new line):
/// none when they [fits] on one line; else the fewest lines that fit, the
/// words shared out evenly, more on the first lines (5 → 3 + 2, else
/// 2 + 3), and the
/// last line never holding a single word when there are two or more. Empty
/// when no split fits (the text then wraps by itself).
Set<int> balancedLines(List<String> words, bool Function(String) fits) {
  final n = words.length;
  if (n < 2 || fits(words.join(' '))) return const {};
  for (var lines = 2; lines <= n; lines++) {
    final even = [
      for (var l = 0; l < lines; l++) n ~/ lines + (l < n % lines ? 1 : 0),
    ];
    // More words on the first lines (3 + 2), or — when the long first line
    // does not fit — on the last ones (2 + 3).
    for (final sizes in [even, even.reversed.toList()]) {
      // A lone last word swaps places with the line before it (2 + 2 + 1
      // → 2 + 1 + 2).
      if (sizes.last == 1 && lines > 1 && sizes[lines - 2] > 1) {
        final before = sizes[lines - 2];
        sizes[lines - 2] = 1;
        sizes[lines - 1] = before;
      }
      final starts = <int>{};
      var at = 0;
      var ok = true;
      for (final size in sizes) {
        if (at > 0) starts.add(at);
        if (!fits(words.sublist(at, at + size).join(' '))) ok = false;
        at += size;
      }
      if (ok) return starts;
    }
  }
  return const {};
}
