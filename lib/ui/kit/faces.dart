// Faces of "Cover & Signal": the status face (DESIGN.md §5.23), the app
// mark (§3.10), the lock veil over a data-free skeleton (§5.25) and the PIN
// result plate (§5.26).
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../../theme/ds.dart';
import '../../theme/ds_nav.dart';
import 'motion.dart';

// ───────────────────────────── §5.23 status face ─────────────────────────────

/// Empty / choose / listening / error face (§5.23): tile 48 · 12 · `title2`
/// · 4 · `subhead` `label2` · optional `footnote` line · optional action.
/// Leading-aligned; never centred on the inner display.
class StatusFace extends StatelessWidget {
  const StatusFace({
    super.key,
    required this.tile,
    required this.title,
    this.subtitle,
    this.footnote,
    this.action,
    this.measure = DsNavSize.faceMeasure,
    this.pulse = false,
    this.steps = const [],
    this.status,
  });

  /// The watch line under the copy (the spread's left page when nothing
  /// waits: the account, then this, then "Check now", §13 A11).
  final Widget? status;

  /// A 48 pt `SignalTile` or `GlyphTile`.
  final Widget tile;

  /// "No sign-in requests".
  final String title;

  /// ≤ 2 lines of copy ("Start “Log in with device” on the other device.").
  final String? subtitle;

  /// The weekly line ("Last 7 days · 2 approved · 1 denied · 1 expired").
  final String? footnote;

  /// A button (Retry, Unlock) or a column of them.
  final Widget? action;

  /// The subtitle's widest line (§5.23 mockups: 330); the Stand's read zone
  /// gives it the zone's width (B51: one line).
  final double measure;

  /// The listening pulse around the tile (§13 A10): only while the app is
  /// really listening (not offline).
  final bool pulse;

  /// Numbered how-to lines under the copy (the spread's right page when
  /// nothing waits, §13 A10).
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(
          child: pulse
              ? PulseRings(size: DsNavSize.faceTile, child: tile)
              : tile,
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(title, style: ds.text.title2.copyWith(color: c.label)),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: measure),
            child: Text(subtitle!,
                style: ds.text.subhead.copyWith(color: c.label2)),
          ),
        ],
        if (status != null) ...[const SizedBox(height: 6), status!],
        if (footnote != null) ...[
          const SizedBox(height: 8),
          Text(footnote!, style: ds.text.footnote.copyWith(color: c.label2)),
        ],
        if (steps.isNotEmpty) ...[
          const SizedBox(height: 24),
          ConstrainedBox(
            constraints:
                const BoxConstraints(maxWidth: DsNavSize.faceStepsMeasure),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, step) in steps.indexed) ...[
                  if (i > 0) const SizedBox(height: 12),
                  FadeUpOnce(
                    delay: DsMotion.stagger * (3 + 2 * i),
                    child: _Step(number: i + 1, text: step),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (action != null) ...[
          SizedBox(height: status != null ? 16 : 24),
          action!,
        ],
      ],
    );
  }
}

/// One numbered how-to line: a 24 pt `control` disc with the numeral, then
/// `subhead` in `label`.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Semantics(
      label: '$number. $text',
      excludeSemantics: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: DsNavSize.stepDisc,
          height: DsNavSize.stepDisc,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: c.control, shape: BoxShape.circle),
          child: Text('$number',
              textScaler: TextScaler.noScaling,
              style: ds.text.footnoteStrong.copyWith(color: c.label2)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(text, style: ds.text.subhead.copyWith(color: c.label)),
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────── §3.10 app mark ──────────────────────────────

/// The app mark (§3.10): a squircle (radius 0.225 × size) filled #000 with
/// a 1 pt #2C2C2E edge in both themes, `shield.check` at 0.56 × size in the
/// `approve` blue, stroke 2 at 56 (scaling with the size). Sizes 28 · 40 ·
/// 48 · 56.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 56, this.semanticLabel});

  final double size;

  /// Null = decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final mark = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: ds.markFill,
          shape: RoundedSuperellipseBorder(
            borderRadius: DsRadius.mark(size),
            side: BorderSide(color: ds.markEdge),
          ),
        ),
        child: Center(
          child: Glyph(AppGlyph.shieldCheck,
              size: size * 0.56, color: ds.markGlyph, strokeWidth: 2),
        ),
      ),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(label: semanticLabel, image: true, child: mark);
  }
}

// ─────────────────────────────── §5.25 lock veil ─────────────────────────────

/// One block of a skeleton: a rounded rect at (start or end, top or
/// bottom), its size (`double.infinity` = to the opposite inset).
typedef _Block = ({
  double x,
  double y,
  double w,
  double h,
  bool page,
  BorderRadius r,
  bool fromEnd,
  bool fromBottom,
});

_Block _b(double x, double y, double w, double h,
        {bool page = false,
        BorderRadius r = const BorderRadius.all(DsRadius.skeleton),
        bool fromEnd = false,
        bool fromBottom = false}) =>
    (
      x: x,
      y: y,
      w: w,
      h: h,
      page: page,
      r: r,
      fromEnd: fromEnd,
      fromBottom: fromBottom
    );

/// A data-free skeleton of the screen under the lock (§5.25): `control`
/// bars (r 6, 12/16 tall), 36 squares, in Requests geometry. It paints its
/// own ground (and the right page on the spread). Text never shows.
class LockSkeleton extends StatelessWidget {
  /// Compact (iPhone, Duo cover): status header bars, a banner block and a
  /// box of three request rows. [top] is below the top safe inset (PH 8,
  /// OUT 12).
  const LockSkeleton.requests({super.key, this.top = 8})
      : _split = false,
        _half = null,
        title = true;

  /// The spread: the request list on the left page (ground), Verify bars on
  /// the right page (page). The halves are physical (left list, right page)
  /// in every locale.
  const LockSkeleton.split({super.key, this.top = 0})
      : _split = true,
        _half = null,
        title = true;

  /// One page of the inner display, laid out by the caller in its own rect
  /// (spread: left / right of the fold; Stand: under / above it): the list
  /// on ground ([LockSkeleton.listPage]) or the Verify bars on page
  /// ([LockSkeleton.verifyPage]). [title] false leaves the list's title bar
  /// to the caller (it keys it).
  const LockSkeleton.listPage({super.key, this.top = 0, this.title = true})
      : _split = false,
        _half = _Half.list;
  const LockSkeleton.verifyPage({super.key, this.top = 0})
      : _split = false,
        _half = _Half.verify,
        title = true;

  final double top;
  final bool _split;
  final _Half? _half;

  /// The list page draws its title bar.
  final bool title;

  /// The list page's title bar (x 20 on its page, y 20, 120×16): the shell
  /// keys it where the page title is.
  static const Rect titleBar = Rect.fromLTWH(20, 20, 120, 16);

  static const double _inf = double.infinity;

  /// Requests (PH: header 62–106, banner 122–186, rows 228–444), inset 16.
  static List<_Block> _requests() => [
        _b(0, 3, 172, 16),
        _b(0, 5, 86, 12, fromEnd: true),
        _b(0, 29, 250, 12),
        _b(0, 60, _inf, 64, r: DsRadius.boxAll),
        _b(0, 166, _inf, 216, page: true, r: DsRadius.boxAll),
        for (var k = 0; k < 3; k++) ...[
          _b(12, 184.0 + 72 * k, 36, 36, r: DsRadius.tile(36)),
          _b(60, 183.0 + 72 * k, 150, 16),
          _b(60, 209.0 + 72 * k, 110, 12),
          _b(16, 185.0 + 72 * k, 52, 12, fromEnd: true),
        ],
      ];

  /// The spread's left page (INL lock board), inset 20.
  static List<_Block> _leftPage({bool title = true}) => [
        if (title) _b(0, 20, 120, 16),
        _b(0, 49, 260, 12),
        _b(0, 73, 200, 12),
        _b(0, 103, _inf, 64, r: DsRadius.boxAll),
        _b(16, 186, 90, 12),
        for (var k = 0; k < 3; k++) ...[
          _b(12, 227.0 + 72 * k, 36, 36, r: DsRadius.tile(36)),
          _b(60, 225.0 + 72 * k, 150, 16),
          _b(60, 251.0 + 72 * k, 110, 12),
          _b(12, 227.0 + 72 * k, 48, 16, fromEnd: true),
        ],
        _b(16, 444, 130, 12),
        for (var k = 0; k < 2; k++) ...[
          _b(12, 486.0 + 60 * k, 22, 22, r: DsRadius.capsule(22)),
          _b(46, 479.0 + 60 * k, 140, 16),
          _b(46, 503.0 + 60 * k, 180, 12),
        ],
      ];

  /// The spread's right page (Verify), content inset 36 / 16.
  static List<_Block> _rightPage(double width) {
    final half = (width - 8) / 2;
    final btn = (width - 12) / 2;
    return [
      _b(0, 116, 240, 20),
      _b(0, 146, 260, 12),
      for (final (i, y) in [204.0, 260.0, 316.0].indexed) ...[
        _b(0, y, half, 48, r: DsRadius.wellAll),
        if (i < 2) _b(half + 8, y, half, 48, r: DsRadius.wellAll),
      ],
      _b(0, 432, half, 56, r: DsRadius.wellAll),
      _b(half + 8, 432, half, 56, r: DsRadius.wellAll),
      _b(0, 28, btn, 50, r: DsRadius.capsule(50), fromBottom: true),
      _b(btn + 12, 28, btn, 50, r: DsRadius.capsule(50), fromBottom: true),
    ];
  }

  Widget _paint(BuildContext context, List<_Block> blocks,
      {required EdgeInsetsDirectional inset, required double width}) {
    final c = Ds.of(context).colors;
    final room = width - inset.start - inset.end;
    return Stack(clipBehavior: Clip.hardEdge, children: [
      for (final b in blocks)
        PositionedDirectional(
          start: b.fromEnd ? null : inset.start + b.x,
          end: b.fromEnd ? inset.end + b.x : null,
          top: b.fromBottom ? null : inset.top + b.y,
          bottom: b.fromBottom ? inset.bottom + b.y : null,
          width: math.min(b.w, math.max(0.0, room - b.x)),
          height: b.h,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: b.page ? c.page : c.control,
              borderRadius: b.r,
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    final safeTop = MediaQuery.paddingOf(context).top;
    switch (_half) {
      case _Half.list:
        return ColoredBox(
          color: c.ground,
          child: LayoutBuilder(
            builder: (context, box) => _paint(context, _leftPage(title: title),
                width: box.maxWidth,
                inset: EdgeInsetsDirectional.fromSTEB(20, top, 20, 0)),
          ),
        );
      case _Half.verify:
        // The page is physical (Verify keeps 36 from the fold, 16 from the
        // strip in every locale), so its bars are laid out left to right.
        return ColoredBox(
          color: c.page,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return Stack(clipBehavior: Clip.hardEdge, children: [
              // The band, clear of the fold band on the page's start side.
              PositionedDirectional(
                start: DsSize.foldClear,
                end: 0,
                top: top,
                height: DsSize.band,
                child: ColoredBox(color: c.control),
              ),
              Positioned.fill(
                child: _paint(context, _rightPage(w - 52),
                    width: w,
                    inset: EdgeInsetsDirectional.fromSTEB(36, top, 16, 20)),
              ),
            ]);
            }),
          ),
        );
      case null:
        break;
    }
    if (!_split) {
      return ColoredBox(
        color: c.ground,
        child: LayoutBuilder(
          builder: (context, box) => _paint(context, _requests(),
              width: box.maxWidth,
              inset: EdgeInsetsDirectional.fromSTEB(16, safeTop + top, 16, 0)),
        ),
      );
    }
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ColoredBox(
            color: c.ground,
            child: LayoutBuilder(
              builder: (context, box) => _paint(context, _leftPage(),
                  width: box.maxWidth,
                  inset:
                      EdgeInsetsDirectional.fromSTEB(20, safeTop + top, 20, 0)),
            ),
          ),
        ),
        Expanded(
          child: ColoredBox(
            color: c.page,
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              return Stack(children: [
                // The band across the right page.
                Positioned(
                  left: 0,
                  right: 0,
                  top: safeTop + top,
                  height: DsSize.band,
                  child: ColoredBox(color: c.control),
                ),
                Positioned.fill(
                  child: _paint(context, _rightPage(w - 52),
                      width: w,
                      inset: EdgeInsetsDirectional.fromSTEB(
                          36, safeTop + top, 16, 20)),
                ),
              ]);
            }),
          ),
        ),
      ],
    );
  }
}

enum _Half { list, verify }

/// The lock veil (§5.25): [skeleton] blurred, a full overlay of the ground
/// colour at 88 %, then [child] (mark, title, count line, button) on top.
/// The skeleton is hidden from screen readers.
class LockVeil extends StatelessWidget {
  const LockVeil({super.key, required this.skeleton, required this.child});

  final Widget skeleton;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Stack(fit: StackFit.expand, children: [
      ExcludeSemantics(
        child: ClipRect(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
                sigmaX: DsMotion.veilBlurSigma, sigmaY: DsMotion.veilBlurSigma),
            child: skeleton,
          ),
        ),
      ),
      ColoredBox(color: ds.veil),
      child,
    ]);
  }
}

// ───────────────────────────── §5.26 PIN result plate ────────────────────────

/// Splits [digits] into groups of four ("48190273" → ["4819", "0273"]);
/// [hidden] gives the same number of "•".
List<String> pinGroups(String digits, {bool hidden = false}) {
  final s = digits.replaceAll(RegExp(r'\s'), '');
  final chars = hidden ? '•' * s.length : s;
  return [
    for (var i = 0; i < chars.length; i += 4)
      chars.substring(i, i + 4 > chars.length ? chars.length : i + 4),
  ];
}

/// The PIN result plate (§5.26): caps label + status; the digits in groups
/// of four (an LTR isolate) + inline buttons; a meta line. A box (`page`,
/// r 16, padding 16) on ground, or [ruled] (no box, spread digits) when it
/// is the spread's right page.
class PinResultPlate extends StatelessWidget {
  const PinResultPlate({
    super.key,
    required this.caption,
    this.status,
    this.digits,
    this.hidden = true,
    this.emptyText,
    this.actions = const [],
    this.meta,
    this.digitsSemanticLabel,
    this.ruled = false,
  });

  /// "Result", "PIN · 8 digits", "Output" (shown upper-cased).
  final String caption;

  /// Trailing on row 1: `DsChip(ChipKind.success, 'Round-trip OK')` or the
  /// plain "Hidden" (`DsChip(ChipKind.seenBefore, 'Hidden')`).
  final Widget? status;

  /// The PIN ("48190273"); null or empty shows [emptyText].
  final String? digits;

  /// "•••• ••••" in `label2` (R11: hidden by default).
  final bool hidden;

  /// "Enter a base PIN and a vector".
  final String? emptyText;

  /// Inline buttons (Show/Hide, Copy — never Copy on PIN Shift, R11).
  final List<Widget> actions;

  /// "Encode · 8 digits · no copy on purpose".
  final String? meta;

  /// Read instead of the digits ("Result 4819 0273", "PIN hidden").
  final String? digitsSemanticLabel;

  /// The spread's right page: no box, `monoPinSpread` digits.
  final bool ruled;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final style = ruled ? ds.text.monoPinSpread : ds.text.monoPin;
    final value = digits ?? '';
    final empty = value.trim().isEmpty;

    Widget digitsBlock() {
      final groups = pinGroups(value, hidden: hidden);
      final wrap = Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(spacing: 12, children: [
          for (final g in groups)
            Text(g,
                maxLines: 1,
                softWrap: false,
                style: style.copyWith(color: hidden ? c.label2 : c.label)),
        ]),
      );
      return Semantics(
        container: true,
        label: digitsSemanticLabel,
        excludeSemantics: digitsSemanticLabel != null,
        child: wrap,
      );
    }

    final row2 = empty
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(emptyText ?? '',
                style: ds.text.body.copyWith(color: c.label2)),
          )
        : LayoutBuilder(
            builder: (context, box) => Row(children: [
              Expanded(
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: digitsBlock()),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions,
                  ),
                ),
              ],
            ]),
          );

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 18),
          child: LayoutBuilder(
            builder: (context, box) => Row(children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(caption.toUpperCase(),
                      style: ds.text.caps.copyWith(color: c.label2)),
                ),
              ),
              if (status != null) ...[
                const SizedBox(width: 8),
                // The 22 pt chip overhangs the 18 pt line by 2 (mockup
                // margin −2), so the plate stays 127 tall; with large text
                // it shrinks to 60 % of the line rather than overflow.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
                  child: SizedBox(
                    height: 18,
                    child: OverflowBox(
                      maxHeight: double.infinity,
                      fit: OverflowBoxFit.deferToChild,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerEnd,
                        child: status,
                      ),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: ruled ? 48 : 41),
          child: Center(child: row2),
        ),
        if (meta != null) ...[
          const SizedBox(height: 8),
          Text(meta!, style: ds.text.footnote.copyWith(color: c.label2)),
        ],
      ],
    );
    // One group; its parts (caption, status, digits, buttons, meta) stay
    // separate elements so the buttons keep their own actions.
    final plate =
        Semantics(container: true, explicitChildNodes: true, child: body);
    if (ruled) return plate;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.page, borderRadius: DsRadius.boxAll),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
        child: plate,
      ),
    );
  }
}
