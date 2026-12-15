import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// The fingerprint phrase, word by word in neutral chips (the accent colour
/// is kept for the Approve button).
///
/// The default look is the request card's (Footnote chips,
/// [AppTypography.footnote]). [FingerprintPhrase.hero] is the Verify pane's: the phrase is
/// the hero there — opaque monospaced tiles at [fontSize] (22–24 pt), never
/// glass, scaled by the text scaler like any text, always in the phrase's
/// own left-to-right order (the other device shows it that way, in every
/// language).
class FingerprintPhrase extends StatelessWidget {
  final String phrase;

  /// Tile mode (the Verify pane) rather than the card's chips.
  final bool hero;

  /// The tiles' font size; null = [AppTypography.title2].
  final double? fontSize;

  /// Tighter tiles (10/8 pt padding instead of 14/10): the stacked Verify
  /// pane, which must show the whole phrase above the fold.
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

  /// Tests find the hero tiles by this key prefix (`fingerprint_tile_<i>`).
  static Key tileKey(int index) => ValueKey('fingerprint_tile_$index');

  @override
  Widget build(BuildContext context) {
    final words = phrase.split('-');
    final theme = Theme.of(context);
    final t = AppTokens.of(context);
    if (hero) {
      return _tiles(context, theme, t, words, fontSize ?? t.text.title2);
    }

    // The words keep the phrase's own left-to-right order in every language
    // (the other device shows it that way, as the Verify tiles do); in a
    // right-to-left layout the chips still line up on the start side.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: t.density.phraseChipGap,
        runSpacing: t.density.phraseChipGap,
        alignment: rtl ? WrapAlignment.end : WrapAlignment.start,
        children: words.map((word) {
          return Container(
            padding: t.density.phraseChipPadding,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(t.shapes.chip),
            ),
            child: Text(
              word,
              style: TextStyle(
                fontSize: t.text.footnote,
                fontFamily: t.text.mono,
                color: theme.colorScheme.onSurface,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _tiles(
    BuildContext context,
    ThemeData theme,
    AppTokens t,
    List<String> words,
    double size,
  ) {
    final cs = theme.colorScheme;
    return Semantics(
      identifier: 'fingerprint_phrase',
      container: true,
      label: semanticsLabel,
      child: Directionality(
        // The phrase is compared word by word with the other device's
        // screen, which shows it left to right.
        textDirection: TextDirection.ltr,
        child: Wrap(
          spacing: t.density.phraseTileGap,
          runSpacing: t.density.phraseTileGap,
          children: [
            for (var i = 0; i < words.length; i++)
              Container(
                key: tileKey(i),
                constraints: const BoxConstraints(minWidth: 56),
                padding: dense
                    ? t.density.phraseTilePaddingDense
                    : t.density.phraseTilePadding,
                decoration: ShapeDecoration(
                  // Opaque: content, never glass.
                  color: cs.surfaceContainerHighest,
                  shape: t.shapes.rounded(
                    t.shapes.control,
                    side: BorderSide(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                      width: 0.5,
                    ),
                  ),
                ),
                child: Text(
                  words[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: size,
                    height: 1.2,
                    fontFamily: t.text.mono,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontWeight: t.text.semibold,
                    color: cs.onSurface,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
