import 'package:flutter/material.dart';
import '../theme/type_scale.dart';

/// The fingerprint phrase, word by word in neutral chips (the accent colour
/// is kept for the Approve button).
///
/// The default look is the request card's (Footnote chips,
/// [TypeScale.footnote]). [FingerprintPhrase.hero] is the Verify pane's: the phrase is
/// the hero there — opaque monospaced tiles at [fontSize] (22–24 pt), never
/// glass, scaled by the text scaler like any text, always in the phrase's
/// own left-to-right order (the other device shows it that way, in every
/// language).
class FingerprintPhrase extends StatelessWidget {
  final String phrase;

  /// Tile mode (Verify pane) with this font size; null = the card's chips.
  final double? fontSize;

  /// Tighter tiles (10/8 pt padding instead of 14/10): the stacked Verify
  /// pane, which must show the whole phrase above the fold.
  final bool dense;

  /// What assistive technology announces before the words (where the
  /// visible "Fingerprint phrase:" label is left out).
  final String? semanticsLabel;

  const FingerprintPhrase({super.key, required this.phrase})
      : fontSize = null,
        dense = false,
        semanticsLabel = null;

  const FingerprintPhrase.hero({
    super.key,
    required this.phrase,
    this.fontSize = 22,
    this.dense = false,
    this.semanticsLabel,
  });

  /// Tests find the hero tiles by this key prefix (`fingerprint_tile_<i>`).
  static Key tileKey(int index) => ValueKey('fingerprint_tile_$index');

  @override
  Widget build(BuildContext context) {
    final words = phrase.split('-');
    final theme = Theme.of(context);
    final size = fontSize;
    if (size != null) return _tiles(context, theme, words, size);

    // The words keep the phrase's own left-to-right order in every language
    // (the other device shows it that way, as the Verify tiles do); in a
    // right-to-left layout the chips still line up on the start side.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: rtl ? WrapAlignment.end : WrapAlignment.start,
        children: words.map((word) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              word,
              style: TextStyle(
                fontSize: TypeScale.footnote,
                fontFamily: 'monospace',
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
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < words.length; i++)
              Container(
                key: tileKey(i),
                constraints: const BoxConstraints(minWidth: 56),
                padding: dense
                    ? const EdgeInsets.symmetric(horizontal: 10, vertical: 8)
                    : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: ShapeDecoration(
                  // Opaque: content, never glass.
                  color: cs.surfaceContainerHighest,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(14),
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
                    fontFamily: 'monospace',
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontWeight: FontWeight.w600,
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
