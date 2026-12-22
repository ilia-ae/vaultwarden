// The Legacy mask's walk (DESIGN.md §9 B15, "Show the walk"): the 20
// characters of the string with the visited positions marked in order, and
// the output plate's value. Drawing only; the logic is in
// legacy_mask_view.dart and lib/pin_tools/mask_pin.dart.
import 'package:flutter/widgets.dart';

import '../../pin_tools/mask_pin.dart' show normalizeMaskInput;
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';

/// The output on the plate: two groups of four characters, LTR, `monoData`
/// 22/28 600 — the characters, or "•••• ••••" while hidden. On a narrow
/// screen at large text the second group wraps under the first.
class LegacyOutputValue extends StatelessWidget {
  const LegacyOutputValue({super.key, required this.chars, required this.shown});

  /// The output, one entry per code point.
  final List<String> chars;
  final bool shown;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final style = ds.pinLegacyOutput
        .copyWith(color: shown ? ds.colors.label : ds.colors.label2);
    final groups = <String>[
      for (var g = 0; g < chars.length; g += 4)
        shown
            ? chars.sublist(g, (g + 4).clamp(0, chars.length)).join()
            : '•' * ((g + 4).clamp(0, chars.length) - g),
    ];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Wrap(
        spacing: DsPinYkSize.groupGap,
        runSpacing: DsSize.s4,
        children: [
          for (final g in groups) Text(g, softWrap: false, style: style),
        ],
      ),
    );
  }
}

/// The 20 characters of the string with the walk drawn over them: each
/// cell shows its position, the output steps that visited it ("→2,5") and
/// the character. A cell visited twice (its output forced to 0) has a
/// `caution` edge. Shown only with "Show the walk" on, since it reveals both
/// the string and the mask; screen readers get the positions line instead.
class LegacyWalkGrid extends StatelessWidget {
  const LegacyWalkGrid({super.key, required this.input, required this.positions});

  final String input;

  /// 0-based positions in walk order (`maskPinPositions`).
  final List<int> positions;

  @override
  Widget build(BuildContext context) {
    final elements = [
      for (final r in normalizeMaskInput(input).runes) String.fromCharCode(r),
    ];
    final steps = <int, List<int>>{};
    for (var i = 0; i < positions.length; i++) {
      steps.putIfAbsent(positions[i], () => []).add(i + 1);
    }
    return Semantics(
      identifier: 'legacy_mask_walk',
      container: true,
      child: ExcludeSemantics(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(
            spacing: DsPinYkSize.walkGap,
            runSpacing: DsPinYkSize.walkGap,
            children: [
              for (var p = 0; p < elements.length; p++)
                _WalkCell(position: p, char: elements[p], visits: steps[p]),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalkCell extends StatelessWidget {
  const _WalkCell(
      {required this.position, required this.char, required this.visits});

  final int position;
  final String char;
  final List<int>? visits;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final visited = visits != null;
    final revisited = visited && visits!.length > 1;
    final edge = !visited
        ? ds.pinWalkIdleEdge
        : (revisited ? ds.pinWalkRevisitEdge : ds.pinWalkVisitedEdge);
    // Position, steps and character each on their own line, so nothing
    // overlaps at any text size.
    return Container(
      constraints: const BoxConstraints(
        minWidth: DsPinYkSize.walkCell,
        minHeight: DsPinYkSize.walkCellTall,
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(6, 3, 6, 4),
      decoration: BoxDecoration(
        color: visited ? ds.pinWalkVisitedFill : null,
        borderRadius: const BorderRadius.all(DsPinRadius.cell),
        border: Border.all(color: edge, width: visited ? Ds.maskedBorder : 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${position + 1}',
              style: ds.text.caption2.copyWith(color: c.label2)),
          Text(
            visited ? '→${visits!.join(',')}' : ' ',
            style: ds.pinWalkSteps
                .copyWith(color: revisited ? c.caution : c.label),
          ),
          Text(char, style: ds.text.monoData.copyWith(color: c.label)),
        ],
      ),
    );
  }
}
