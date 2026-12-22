// PIN 24's mirror of the typed BIP39 words (DESIGN.md §5.5 wells, §5.17,
// R4, R11): one cell per word under the seed field, numbered, in groups of
// four. Moved here from the shared pin_widgets.dart (only PIN 24 uses it).
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../pin_tools/bip39.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../../ui/pin/pin_kit.dart' show PinSurface;

/// Mirror of the typed BIP39 words: [target] cells in groups of four, each
/// with its 1-based number and its check state.
///
/// With [reveal] off every typed word shows the same fixed mask (`••••`),
/// so neither the word nor its length leaks; the states stay visible as an
/// edge colour plus a glyph (R4: `octagon.x` not in the wordlist,
/// `triangle.exclamation` still being typed). Screen readers get "Word 3,
/// valid" — never the word.
///
/// The cells are wells (`well` fill, `wellEdge`, r 12) recessed into a
/// `page` box on ground; on page (Stand top half) they sit on the page
/// itself. They grow with the text scale; a group of four that no longer
/// fits one line wraps to two (or one) cells per line, and wide panes put
/// two groups side by side.
class PinWordCells extends StatelessWidget {
  const PinWordCells({
    super.key,
    required this.words,
    required this.states,
    required this.target,
    required this.reveal,
  });

  final List<String> words;
  final List<Bip39WordState> states;
  final int target;
  final bool reveal;

  /// Fixed-width mask for every typed word.
  static const mask = '••••';

  /// The mark of a cell nobody typed into yet.
  static const empty = '•';

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final onPage = PinSurface.onPageOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final line = ds.text.monoDataRow.fontSize! * ds.text.monoDataRow.height!;
    final factor = scaler.scale(line) / line;
    // An 8-letter word at the user's text size (cells may shrink 10 %; the
    // word then scales down a little).
    final minCell = DsPinSize.wordCell * factor;
    // Number line + word line + 4 above and below.
    final cellHeight =
        math.max(DsPinSize.wordCellTall, 2 * scaler.scale(line) + DsSize.s8);
    const cellGap = DsSize.s8;
    const groupGap = DsSize.s12;
    final grid = Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double need(int n) => n * minCell * 0.9 + (n - 1) * cellGap;
          final perLine = need(4) <= width ? 4 : (need(2) <= width ? 2 : 1);
          final groupsPerRow = perLine < 4
              ? 1
              : ((width + groupGap) / (4 * minCell + 3 * cellGap + groupGap))
                  .floor()
                  .clamp(1, 4);
          final groupWidth =
              (width - (groupsPerRow - 1) * groupGap) / groupsPerRow;
          final cellWidth = (groupWidth - (perLine - 1) * cellGap) / perLine;
          Widget cell(int i) => _WordCell(
                index: i,
                width: cellWidth,
                height: cellHeight,
                word: i < words.length ? words[i] : null,
                state: i < states.length ? states[i] : null,
                reveal: reveal,
              );
          final groups = <Widget>[];
          for (var g = 0; g < target; g += 4) {
            final end = math.min(g + 4, target);
            final lines = <Widget>[];
            for (var l = g; l < end; l += perLine) {
              lines.add(Row(
                children: [
                  for (var i = l; i < l + perLine && i < end; i++) ...[
                    if (i > l) const SizedBox(width: cellGap),
                    cell(i),
                  ],
                ],
              ));
            }
            groups.add(SizedBox(
              width: groupWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const SizedBox(height: cellGap),
                    lines[i],
                  ],
                ],
              ),
            ));
          }
          return Wrap(
            spacing: groupGap,
            runSpacing: perLine < 4 ? groupGap : cellGap,
            children: groups,
          );
        },
      ),
    );
    if (onPage) return grid;
    return DecoratedBox(
      decoration:
          BoxDecoration(color: ds.colors.page, borderRadius: DsRadius.boxAll),
      child: Padding(padding: const EdgeInsets.all(DsSize.s12), child: grid),
    );
  }
}

class _WordCell extends StatelessWidget {
  const _WordCell({
    required this.index,
    required this.width,
    required this.height,
    required this.word,
    required this.state,
    required this.reveal,
  });

  final int index;
  final double width;
  final double height;
  final String? word;
  final Bip39WordState? state;
  final bool reveal;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final (Color edge, AppGlyph? glyph, String stateLabel) = switch (state) {
      Bip39WordState.valid => (ds.pinCellEdge, null, l.pinWordStateValid),
      Bip39WordState.partial => (
          ds.pinCellPending,
          AppGlyph.triangleExclamation,
          l.pinWordStatePartial
        ),
      Bip39WordState.invalid =>
        (ds.pinCellError, AppGlyph.octagonX, l.pinWordStateInvalid),
      null => (ds.pinCellEdge, null, l.pinWordStateEmpty),
    };
    final typed = word != null;
    final text = !typed ? PinWordCells.empty : (reveal ? word! : PinWordCells.mask);
    return Semantics(
      label: l.pinWordCellSemantics(index + 1, stateLabel),
      container: true,
      child: ExcludeSemantics(
        child: Container(
          width: width,
          height: height,
          padding: const EdgeInsetsDirectional.fromSTEB(
              DsSize.s8, DsSize.s4, DsSize.s8, DsSize.s4),
          decoration: BoxDecoration(
            color: ds.pinCellFill,
            borderRadius: const BorderRadius.all(DsPinRadius.cell),
            border: Border.all(color: edge),
          ),
          // The number on its own line: it never overlaps the word, at any
          // text size.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: Text('${index + 1}',
                      maxLines: 1,
                      style: ds.text.monoNumeral.copyWith(color: c.label2)),
                ),
                if (glyph != null) Glyph(glyph, size: 12, color: edge, strokeWidth: 2),
              ]),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text,
                      maxLines: 1,
                      style: ds.text.monoDataRow.copyWith(
                        color: !typed ? c.label3 : (reveal ? c.label : c.label2),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
