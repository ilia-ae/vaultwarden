// The PIN tools' page grammar (DESIGN.md §5.14–§5.19, §5.26, §9 B11–B15,
// B36, B44, B53, §13 A2): where a tool's parts go in each frame, and the
// few pieces every tool shares (blocks, groups, the result plate, Learn
// rows, the eye toggle, sheets and pickers that a wipe closes).
//
// A tool builds one [PinToolLayout] with named parts; the layout reads the
// frame from [PinPlace] (provided by PinArea) and places them:
//
//   phone / cover  one scroll: banners · plate · fields · tail · rest · Learn
//                  · footer; with the keyboard up the plate stays pinned
//                  above the scroll (A2: plate, base PIN and vector stay
//                  visible over the number pad on the cover);
//   spread         left page (ground): header · intro · banners · fields ·
//                  tail · rest · footer; right page (page, ruled): plate ·
//                  Learn;
//   Stand / Desk   top half (page): top bar · plate · fields; bottom half
//                  (ground): banners · tail · rest · Learn · footer; nothing
//                  in the fold band (R8).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../../screens/pin/pin_session.dart';
import '../../theme/ds.dart';
import '../../theme/ds_pin.dart';
import '../frame.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/overlays.dart';
import '../kit/rows.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';

/// Why the PIN content is covered right now.
enum PinVeil {
  none,

  /// The app is not active (app switcher, Control Center, a system alert):
  /// covered, but nothing is wiped, so a paste alert does not lose input.
  inactive,

  /// iOS reports screen recording, AirPlay or mirroring: covered and the
  /// keyboard is dismissed until capture stops.
  captured,
}

/// Where the PIN area is drawn: given by PinArea to the tool page under it.
class PinPlace extends InheritedWidget {
  const PinPlace({
    super.key,
    required this.frame,
    required this.geometry,
    required this.header,
    required this.veil,
    required this.openTool,
    this.keyboard = false,
    this.notices = const [],
    this.intro,
    required super.child,
  });

  final UiFrame frame;
  final FrameGeometry geometry;

  /// Phone nav row, cover title row, spread left-page header or Stand top
  /// bar (built by PinArea; it carries no values and is never veiled).
  final Widget header;
  final PinVeil veil;

  /// The keyboard is up. PinArea already ends above it (the content below
  /// sees no keyboard inset); the compact layouts pin the plate meanwhile.
  final bool keyboard;

  /// The area's own banners (wiped, screenshot, pasted secret, seed in
  /// memory, test build), shown above a tool's banners.
  final List<Widget> notices;

  /// The spread's left page: the PIN intro under the header.
  final Widget? intro;

  /// Opens another tool. [confirm] (default) asks first when the open tool
  /// holds values ("Switch to PIN 24? Values in PIN Shift will be wiped.");
  /// a tool that sends the user on with a purpose (YubiKey → PIN 24 for the
  /// seed, and back) passes false.
  final void Function(PinTool tool, {bool confirm}) openTool;

  static PinPlace? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PinPlace>();

  /// The place at [context]; a bare phone place outside a PinArea.
  static PinPlace of(BuildContext context) => maybeOf(context)!;

  /// The frame at [context] (phone outside a PinArea).
  static UiFrame frameOf(BuildContext context) =>
      maybeOf(context)?.frame ?? UiFrame.phone;

  @override
  bool updateShouldNotify(PinPlace old) => true;
}

/// Whether the content under it sits on `page` (spread right page, Stand
/// top half, sheets) or on `ground`: fields take `control` on page and
/// `field` on ground; groups are ruled on page and boxed on ground.
class PinSurface extends InheritedWidget {
  const PinSurface({super.key, required this.onPage, required super.child});

  final bool onPage;

  static bool onPageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PinSurface>()?.onPage ?? false;

  @override
  bool updateShouldNotify(PinSurface old) => old.onPage != onPage;
}

/// Whether the keyboard is up over the PIN area at [context].
bool pinKeyboardUp(BuildContext context) =>
    PinPlace.maybeOf(context)?.keyboard ??
    MediaQuery.viewInsetsOf(context).bottom > 0;

// ─────────────────────────────────────────────────────────────────────────────
// The tool page
// ─────────────────────────────────────────────────────────────────────────────

/// A tool page: the parts of a tool, placed per frame (see the file header).
///
/// Every list holds *blocks* (usually [PinBlock]s); the layout puts the
/// block gap between them (24, 16 on the cover). [fieldsTail] hangs 8 under
/// the last field (e.g. "Saved vectors" under the vector) except on Stand,
/// where it opens the ground half. [learn] holds the rows of the LEARN
/// group ([PinLearnRow]); the layout adds its header and group.
class PinToolLayout extends StatelessWidget {
  const PinToolLayout({
    super.key,
    this.banners = const [],
    this.plate,
    this.fields = const [],
    this.fieldsTail = const [],
    this.rest = const [],
    this.learn = const [],
    this.footer = const [],
    this.identifier,
  });

  final List<Widget> banners;

  /// The result plate ([PinPlate]); null when the tool has none.
  final Widget? plate;
  final List<Widget> fields;
  final List<Widget> fieldsTail;
  final List<Widget> rest;
  final List<Widget> learn;
  final List<Widget> footer;

  /// Semantics identifier of the tool page (e.g. `pin_shift_view`).
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final place = PinPlace.maybeOf(context);
    final frame = place?.frame ?? UiFrame.phone;
    final page = switch (frame) {
      UiFrame.phone || UiFrame.cover => _compact(context, place, frame),
      UiFrame.spread => _spread(context, place!),
      UiFrame.stand || UiFrame.desk => _stacked(context, place!),
    };
    return Semantics(
      identifier: identifier,
      container: true,
      explicitChildNodes: true,
      child: page,
    );
  }

  List<Widget> _learnBlock(BuildContext context) {
    if (learn.isEmpty) return const [];
    final l = AppLocalizations.of(context)!;
    return [
      PinBlock(
        title: l.pinSectionLearn,
        identifier: 'pin_learn',
        children: [PinGroup(children: learn)],
      ),
    ];
  }

  /// Fields with the tail hung 8 under the last one.
  List<Widget> _fieldsWithTail(double gap) {
    if (fields.isEmpty) return pinSpaced(fieldsTail, gap);
    return [
      ...pinSpaced(fields, gap),
      for (final t in fieldsTail) ...[
        const SizedBox(height: DsPinSize.inner),
        t,
      ],
    ];
  }

  Widget _compact(BuildContext context, PinPlace? place, UiFrame frame) {
    final cover = frame == UiFrame.cover;
    final gap = cover ? DsPinSize.blockGapTight : DsPinSize.blockGap;
    final keyboard = pinKeyboardUp(context);
    final veil = place?.veil ?? PinVeil.none;
    final pinned = keyboard && plate != null;
    final top = cover ? 0.0 : DsPinSize.phoneTop;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final bottom = keyboard
        ? DsPinSize.pageEnd
        : (cover ? DsPinSize.blockGapTight : safeBottom + DsPinSize.pageEnd);
    final head = [...?place?.notices, ...banners];
    final groups = <List<Widget>>[
      if (head.isNotEmpty) pinSpaced(head, DsPinSize.blockGapTight),
      if (plate != null && !pinned) [plate!],
      if (fields.isNotEmpty || fieldsTail.isNotEmpty) _fieldsWithTail(gap),
      if (rest.isNotEmpty) pinSpaced(rest, gap),
      if (learn.isNotEmpty) _learnBlock(context),
      if (footer.isNotEmpty) pinSpaced(footer, gap),
    ];
    final content = <Widget>[];
    for (var i = 0; i < groups.length; i++) {
      if (i > 0) {
        // Banners sit 16 above the plate (B13, B15).
        content.add(SizedBox(
            height: i == 1 && head.isNotEmpty ? DsPinSize.blockGapTight : gap));
      }
      content.addAll(groups[i]);
    }
    final ground = Ds.of(context).colors.ground;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pinned)
          Padding(
            padding: EdgeInsets.fromLTRB(DsSize.marginCompact, top,
                DsSize.marginCompact, DsPinSize.blockGapTight),
            child: plate,
          ),
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(DsSize.marginCompact,
                    pinned ? 0 : top, DsSize.marginCompact, bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: content,
                ),
              ),
            ),
            if (!cover)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: ScrollEdge(background: ground, up: true, height: 8),
              ),
          ]),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (place != null) place.header,
        Expanded(
          child: PinSurface(
            onPage: false,
            child: PinVeiled(veil: veil, child: body),
          ),
        ),
      ],
    );
  }

  Widget _spread(BuildContext context, PinPlace place) {
    final g = place.geometry;
    final ds = Ds.of(context);
    final originX = g.content.left;
    final foldL = g.fold!.left - originX;
    final foldX = g.left!.right - originX;
    final foldR = g.fold!.right - originX;
    final belowArea = g.padding.bottom;
    final left = <Widget>[
      if (place.intro != null) place.intro!,
      ...pinSpaced([...place.notices, ...banners], DsPinSize.blockGapTight),
      ..._fieldsWithTail(DsPinSize.blockGapTight),
      if (rest.isNotEmpty) ...[
        const SizedBox(height: DsPinSize.blockGap),
        ...pinSpaced(rest, DsPinSize.blockGap),
      ],
      if (footer.isNotEmpty) ...[
        const SizedBox(height: DsPinSize.blockGap),
        ...pinSpaced(footer, DsPinSize.blockGap),
      ],
    ];
    final right = <Widget>[
      if (plate != null) plate!,
      if (learn.isNotEmpty) ...[
        if (plate != null) const SizedBox(height: DsPinSize.blockGapTight),
        ..._learnBlock(context),
      ],
    ];
    return Stack(clipBehavior: Clip.none, children: [
      // The right page runs to the bottom edge of the display.
      Positioned(
        left: foldX,
        right: 0,
        top: 0,
        bottom: -belowArea,
        child: ColoredBox(color: ds.colors.page),
      ),
      Positioned(
        left: 0,
        top: 0,
        bottom: 0,
        width: foldL,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: DsSize.marginSpreadLeft),
              child: place.header,
            ),
            Expanded(
              child: PinSurface(
                onPage: false,
                child: PinVeiled(
                  veil: place.veil,
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(
                        DsSize.marginSpreadLeft,
                        0,
                        DsSize.marginSpreadLeft,
                        DsPinSize.pageEnd),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _withIntroGap(left),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      Positioned(
        left: foldR,
        right: 0,
        top: 0,
        bottom: 0,
        child: PinSurface(
          onPage: true,
          child: PinVeiled(
            veil: place.veil,
            face: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  DsSize.s16,
                  DsPinSize.spreadRightTop - DsSize.s16,
                  DsSize.s16,
                  DsPinSize.pageEnd),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: right,
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  /// The intro is followed by 16, as are banners.
  List<Widget> _withIntroGap(List<Widget> left) {
    final out = <Widget>[];
    for (var i = 0; i < left.length; i++) {
      out.add(left[i]);
      final next = i + 1 < left.length ? left[i + 1] : null;
      if (i == 0 && next != null && next is! SizedBox) {
        out.add(const SizedBox(height: DsPinSize.blockGapTight));
      }
    }
    return out;
  }

  Widget _stacked(BuildContext context, PinPlace place) {
    final g = place.geometry;
    final ds = Ds.of(context);
    final originY = g.padding.top;
    final foldTop = g.fold!.top - originY;
    final foldBottom = g.fold!.bottom - originY;
    final top = <Widget>[
      if (plate != null) plate!,
      if (fields.isNotEmpty) ...[
        if (plate != null) const SizedBox(height: DsPinSize.blockGap),
        ...pinSpaced(fields, DsPinSize.blockGapTight),
      ],
    ];
    final bottom = <Widget>[
      ...pinSpaced(
          [...place.notices, ...banners, ...fieldsTail], DsPinSize.blockGapTight),
      if (rest.isNotEmpty) ...[
        if (place.notices.isNotEmpty || banners.isNotEmpty || fieldsTail.isNotEmpty)
          const SizedBox(height: DsPinSize.blockGap),
        ...pinSpaced(rest, DsPinSize.blockGap),
      ],
      if (learn.isNotEmpty) ...[
        const SizedBox(height: DsPinSize.blockGap),
        ..._learnBlock(context),
      ],
      if (footer.isNotEmpty) ...[
        const SizedBox(height: DsPinSize.blockGap),
        ...pinSpaced(footer, DsPinSize.blockGap),
      ],
    ];
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final topH = foldTop.clamp(0.0, h);
      final bottomTop = foldBottom.clamp(0.0, h);
      return Stack(clipBehavior: Clip.none, children: [
        // The status bar over the page half is page too (§4.4).
        Positioned(
          left: 0,
          right: 0,
          top: -originY,
          height: originY,
          child: ColoredBox(color: ds.colors.page),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: topH,
          child: ColoredBox(
            color: ds.colors.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                place.header,
                Expanded(
                  child: PinSurface(
                    onPage: true,
                    child: PinVeiled(
                      veil: place.veil,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(DsSize.marginStand,
                            DsPinSize.standTop, DsSize.marginStand, DsSize.s16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: top,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: bottomTop,
          height: h - bottomTop,
          child: PinSurface(
            onPage: false,
            child: PinVeiled(
              veil: place.veil,
              face: false,
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(
                    DsSize.marginStand,
                    DsPinSize.standBottomTop,
                    DsSize.marginStand,
                    DsPinSize.pageEnd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: bottom,
                ),
              ),
            ),
          ),
        ),
      ]);
    });
  }
}

/// [blocks] with [gap] between them.
List<Widget> pinSpaced(List<Widget> blocks, double gap) => [
      for (var i = 0; i < blocks.length; i++) ...[
        if (i > 0) SizedBox(height: gap),
        blocks[i],
      ],
    ];

// ─────────────────────────────────────────────────────────────────────────────
// Privacy cover
// ─────────────────────────────────────────────────────────────────────────────

/// [child] under the privacy cover while [veil] is on: the content stays
/// mounted (input survives a brief `inactive`) but nothing of it is painted
/// or announced, so the app-switcher snapshot and a recording show only the
/// cover. [face] draws the cover's glyph and words (one per screen).
class PinVeiled extends StatelessWidget {
  const PinVeiled({
    super.key,
    required this.veil,
    required this.child,
    this.face = true,
  });

  final PinVeil veil;
  final Widget child;
  final bool face;

  @override
  Widget build(BuildContext context) {
    final covered = veil != PinVeil.none;
    return Stack(fit: StackFit.expand, children: [
      Offstage(
        offstage: covered,
        child: TickerMode(enabled: !covered, child: child),
      ),
      if (covered) PinPrivacyCover(veil: veil, face: face),
    ]);
  }
}

/// The opaque cover: "Hidden while Vault Approver isn't in front" (or, while
/// the screen is recorded or mirrored, why and how to continue).
class PinPrivacyCover extends StatelessWidget {
  const PinPrivacyCover({super.key, required this.veil, this.face = true});

  final PinVeil veil;
  final bool face;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final captured = veil == PinVeil.captured;
    final onPage = PinSurface.onPageOf(context);
    return Semantics(
      identifier: 'pin_privacy_cover',
      container: true,
      child: ColoredBox(
        color: onPage ? ds.colors.page : ds.colors.ground,
        child: !face
            ? const SizedBox.expand()
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                    DsSize.marginCompact, DsSize.s40, DsSize.marginCompact, 0),
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: StatusFace(
                    tile: GlyphTile(
                        captured ? AppGlyph.rectangleSlash : AppGlyph.eyeSlash,
                        size: 48),
                    title: captured ? l.pinHiddenCaptured : l.pinHiddenNotFront,
                    subtitle: captured ? l.pinHiddenCapturedHint : null,
                  ),
                ),
              ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Blocks, groups, rows
// ─────────────────────────────────────────────────────────────────────────────

/// A section: an optional caps header ("1 · BASE PIN") with a trailing
/// widget, its parts 8 apart, an optional footer (≤ 2 lines, §6).
class PinBlock extends StatelessWidget {
  const PinBlock({
    super.key,
    this.title,
    this.trailing,
    required this.children,
    this.footer,
    this.identifier,
  });

  /// Shown upper-cased; numbered by the tool ("1 · Base PIN").
  final String? title;
  final Widget? trailing;
  final List<Widget> children;
  final String? footer;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) _BlockHeader(title: title!, trailing: trailing),
        ...pinSpaced(children, DsPinSize.inner),
        if (footer != null) SectionFooter(footer!),
      ],
    );
    if (identifier == null) return column;
    return Semantics(
      identifier: identifier,
      container: true,
      explicitChildNodes: true,
      child: column,
    );
  }
}

/// [SectionHeader]'s look (§5.14: `caps` `label2`, inset 16, 8 above the
/// box); a trailing widget ("24 words", "From backup") moves under the
/// title when both do not fit one line (large text, long translations).
class _BlockHeader extends StatelessWidget {
  const _BlockHeader({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    if (trailing == null) return SectionHeader(title);
    final ds = Ds.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(
          start: DsSize.s16, end: DsSize.s16, bottom: DsSize.s8),
      child: Semantics(
        header: true,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: DsSize.s8,
          runSpacing: DsSize.s4,
          children: [
            Text(title.toUpperCase(),
                style: ds.text.caps.copyWith(color: ds.colors.label2)),
            trailing!,
          ],
        ),
      ),
    );
  }
}

/// A banner on ground (§5.3): tile 28 · `subhead` 600 text · optional
/// [trailing] (a short action or a close button) on the text's line, and
/// [actions] on a line of their own under it, at the end. With large text
/// the trailing action joins that line too, so a label never squeezes or
/// overflows the text. info = `page` fill with `info.circle`; caution /
/// danger = their washes and tiles.
class PinBannerBox extends StatelessWidget {
  const PinBannerBox({
    super.key,
    required this.text,
    this.kind = BannerKind.info,
    this.trailing,
    this.actions = const [],
  });

  final String text;
  final BannerKind kind;
  final Widget? trailing;
  final List<Widget> actions;

  /// Above this text scale the trailing action moves under the text.
  static const double stackedScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final (fill, tile, glyph) = switch (kind) {
      BannerKind.pace => (c.cautionWash, SignalKind.pace, null),
      BannerKind.caution => (c.cautionWash, SignalKind.caution, null),
      BannerKind.account ||
      BannerKind.danger =>
        (c.dangerWash, SignalKind.danger, null),
      BannerKind.info => (c.page, SignalKind.neutral, AppGlyph.infoCircle),
    };
    final large =
        MediaQuery.textScalerOf(context).scale(1) > stackedScale;
    final below = [
      if (large && trailing != null) trailing!,
      ...actions,
    ];
    final line = Row(children: [
      SignalTile(tile, size: 28, glyph: glyph),
      const SizedBox(width: DsSize.s12),
      Expanded(
        child: Text(text, style: ds.text.subheadStrong.copyWith(color: c.label)),
      ),
      if (!large && trailing != null) ...[
        const SizedBox(width: DsSize.s8),
        trailing!,
      ],
    ]);
    return ClipRRect(
      borderRadius: DsRadius.boxAll,
      child: ColoredBox(
        color: fill,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
            child: below.isEmpty
                ? line
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      line,
                      const SizedBox(height: DsSize.s8),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: DsSize.s8,
                          runSpacing: DsSize.s8,
                          children: below,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Rows grouped as a box on ground or ruled on page (§5.15).
class PinGroup extends StatelessWidget {
  const PinGroup({super.key, required this.children, this.dividerIndent});

  final List<Widget> children;

  /// Where the hairline between rows starts on ground (default 16, the row
  /// text); on page hairlines run across the content width.
  final double? dividerIndent;

  /// The horizontal padding a row needs in a group at [context]: 16 in a
  /// box, none when ruled on page (the text starts at the content edge).
  static EdgeInsetsDirectional rowPadding(BuildContext context) =>
      PinSurface.onPageOf(context)
          ? EdgeInsetsDirectional.zero
          : const EdgeInsetsDirectional.symmetric(horizontal: DsSize.s16);

  @override
  Widget build(BuildContext context) {
    if (PinSurface.onPageOf(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Hairline(),
          RuledRows(children: children),
          const Hairline(),
        ],
      );
    }
    return InsetBox(
        dividerIndent: dividerIndent ?? DsSize.s16, children: children);
  }
}

/// A row of the LEARN group: label · chevron; it opens a Learn sheet.
class PinLearnRow extends StatelessWidget {
  const PinLearnRow({
    super.key,
    required this.label,
    required this.onTap,
    this.identifier,
  });

  final String label;
  final VoidCallback onTap;
  final String? identifier;

  @override
  Widget build(BuildContext context) => NavRow(
        label: label,
        onTap: onTap,
        identifier: identifier,
        padding: PinGroup.rowPadding(context),
      );
}

/// The eye toggle of a secret field or value: `eye` / `eye.slash` 20
/// `label2` in a 44 hit area, named for VoiceOver ("Show base PIN").
class PinEyeToggle extends StatelessWidget {
  const PinEyeToggle({
    super.key,
    required this.shown,
    required this.onPressed,
    required this.showLabel,
    required this.hideLabel,
    this.identifier,
  });

  final bool shown;
  final VoidCallback? onPressed;
  final String showLabel, hideLabel;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    final toggle = Pressable(
      onTap: onPressed,
      semanticLabel: shown ? hideLabel : showLabel,
      excludeChildSemantics: true,
      child: SizedBox.square(
        dimension: DsSize.hit,
        child: Center(
          child: Glyph(shown ? AppGlyph.eyeSlash : AppGlyph.eye,
              size: 20, color: c.label2),
        ),
      ),
    );
    if (identifier == null) return toggle;
    return Semantics(identifier: identifier, child: toggle);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// The result plate (§5.26)
// ─────────────────────────────────────────────────────────────────────────────

/// The result plate of a tool: a box on ground; ruled (no box, hairlines,
/// spread digits) on page — the spread's right page and the Stand top half.
///
/// Digits ([digits], grouped by four, `monoPin`) or any [value] widget (a
/// password, a 20-character output). Hidden by default (R11): the caller
/// passes [hidden] and the Show / Hide (and, never on PIN Shift, Copy)
/// inline buttons in [actions].
class PinPlate extends StatelessWidget {
  const PinPlate({
    super.key,
    required this.caption,
    this.status,
    this.digits,
    this.value,
    this.hidden = true,
    this.emptyText,
    this.actions = const [],
    this.meta,
    this.semanticLabel,
    this.identifier,
    this.ruledTop,
  });

  /// "Result", "PIN · 8 digits", "Output" (shown upper-cased).
  final String caption;

  /// Trailing on the caption line: a success chip ("Round-trip OK") or the
  /// plain "Hidden" ([PinPlate.hiddenStatus]).
  final Widget? status;
  final String? digits;

  /// Replaces the digits (a password, a string output).
  final Widget? value;
  final bool hidden;

  /// Row 2 while there is nothing to show ("Enter a base PIN and a vector").
  final String? emptyText;
  final List<Widget> actions;

  /// "Encode · 8 digits · no copy on purpose", "Copied · clears in 60 s".
  final String? meta;

  /// Read instead of the digits ("Result, 8 digits, hidden").
  final String? semanticLabel;

  /// Semantics identifier of the value line (e.g. `pin24_output`).
  final String? identifier;

  /// Ruled: draw the top hairline (Stand: under the top bar). Default: on
  /// the Stand top half only.
  final bool? ruledTop;

  /// The plain "Hidden" status of row 1.
  static Widget hiddenStatus(BuildContext context) => DsChip(
      ChipKind.seenBefore, AppLocalizations.of(context)!.pinHiddenChip);

  @override
  Widget build(BuildContext context) {
    final ruled = PinSurface.onPageOf(context);
    final frame = PinPlace.frameOf(context);
    Widget plate;
    if (value == null) {
      plate = PinResultPlate(
        caption: caption,
        status: status,
        digits: digits,
        hidden: hidden,
        emptyText: emptyText,
        actions: actions,
        meta: meta,
        digitsSemanticLabel: semanticLabel,
        ruled: ruled,
      );
      if (identifier != null) {
        plate = Semantics(identifier: identifier, container: true, child: plate);
      }
    } else {
      plate = _CustomPlate(
        caption: caption,
        status: status,
        value: value!,
        actions: actions,
        meta: meta,
        semanticLabel: semanticLabel,
        identifier: identifier,
        ruled: ruled,
      );
    }
    if (!ruled) return plate;
    final top = ruledTop ?? (frame == UiFrame.stand || frame == UiFrame.desk);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (top) const Hairline(),
        Padding(
          padding: EdgeInsets.only(top: top ? DsSize.s16 : 0, bottom: DsSize.s16),
          child: plate,
        ),
        const Hairline(),
      ],
    );
  }
}

/// [PinResultPlate]'s anatomy with any value widget on row 2.
class _CustomPlate extends StatelessWidget {
  const _CustomPlate({
    required this.caption,
    required this.status,
    required this.value,
    required this.actions,
    required this.meta,
    required this.semanticLabel,
    required this.identifier,
    required this.ruled,
  });

  final String caption;
  final Widget? status;
  final Widget value;
  final List<Widget> actions;
  final String? meta;
  final String? semanticLabel;
  final String? identifier;
  final bool ruled;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    Widget shown = Semantics(
      identifier: identifier,
      container: true,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: Directionality(textDirection: TextDirection.ltr, child: value),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Row 1 as in PinResultPlate: the status takes at most 60 % and
        // overhangs the 18 caption line (large text scales it down).
        LayoutBuilder(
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
        const SizedBox(height: 8),
        // Value and buttons share the line while they fit (UX #19: an
        // 8-digit PIN stays on one line); otherwise the buttons go under
        // the value, which then wraps only by whole groups.
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: ruled ? 48 : 41),
          child: actions.isEmpty
              ? Align(alignment: AlignmentDirectional.centerStart, child: shown)
              : OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 8,
                  overflowSpacing: 8,
                  children: [
                    shown,
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                ),
        ),
        if (meta != null) ...[
          const SizedBox(height: 8),
          Text(meta!, style: ds.text.footnote.copyWith(color: c.label2)),
        ],
      ],
    );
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

// ─────────────────────────────────────────────────────────────────────────────
// Sheets, pickers and alerts that a wipe closes
// ─────────────────────────────────────────────────────────────────────────────

/// Where a sheet or alert opens on the unfolded Duo: the half that holds
/// [context] (R8: dialogs open in one half).
Offset? pinAnchorPoint(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// Where a sheet that asks for text opens: on Stand / Desk the top half,
/// which the keyboard (it rises in the bottom half, §1.10, §4.5) leaves
/// free; elsewhere as [pinAnchorPoint].
Offset? pinInputAnchorPoint(BuildContext context) {
  final g = FrameGeometry.fromContext(context);
  final top = g.left;
  if (g.frame.isStacked && top != null) return top.center;
  return pinAnchorPoint(context);
}

/// Registers a route opened by the PIN tools with [session]: every full
/// wipe removes it (its future completes with null), so no sheet or alert
/// outlives the values it is about.
VoidCallback _registerRoute(PinSession session, BuildContext Function() at) =>
    session.registerDialog(() {
      final c = at();
      if (!c.mounted) return;
      final route = ModalRoute.of(c);
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });

/// [showDsSheet] for the PIN tools (closed by every full wipe). It opens in
/// the half of the unfolded Duo given by [anchorPoint] (window point), by
/// default the half that holds [context].
Future<T?> showPinSheet<T>({
  required BuildContext context,
  required PinSession session,
  required WidgetBuilder builder,
  bool large = false,
  Offset? anchorPoint,
}) {
  BuildContext? sheetContext;
  final unregister = _registerRoute(session, () => sheetContext!);
  return showDsSheet<T>(
    context,
    large: large,
    anchorPoint: anchorPoint ?? pinAnchorPoint(context),
    dismissLabel: AppLocalizations.of(context)!.pinDismiss,
    builder: (context) {
      sheetContext = context;
      session.touch();
      return builder(context);
    },
  ).whenComplete(unregister);
}

/// A Learn page in a large sheet: `title3` title, scrolling [children]
/// (paragraphs, code blocks), "Done" at the bottom. Closed by every wipe.
/// Done carries [doneIdentifier], else `<identifier>_done`.
Future<void> showPinLearn({
  required BuildContext context,
  required PinSession session,
  required String title,
  required List<Widget> Function(BuildContext context) children,
  String? identifier,
  String? doneIdentifier,
}) {
  final l = AppLocalizations.of(context)!;
  return showPinSheet<void>(
    context: context,
    session: session,
    large: true,
    builder: (context) {
      final ds = Ds.of(context);
      return PinSurface(
        onPage: true,
        child: Semantics(
          identifier: identifier,
          container: true,
          explicitChildNodes: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                namesRoute: true,
                child: Text(title, style: ds.text.title3),
              ),
              const SizedBox(height: DsSize.s12),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children(context),
                  ),
                ),
              ),
              const SizedBox(height: DsSize.s12),
              DsButton.neutral(
                label: l.done,
                maxWidth: DsButton.primaryMaxWidth,
                semanticsIdentifier: doneIdentifier ??
                    (identifier == null ? null : '${identifier}_done'),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// A paragraph on a Learn page (`subhead` `label`, or `label2` as [muted]).
class PinLearnText extends StatelessWidget {
  const PinLearnText(this.text, {super.key, this.muted = false, this.heading = false});

  final String text;
  final bool muted;

  /// A `headline` sub-heading.
  final bool heading;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final style = heading
        ? ds.text.headline
        : ds.text.subhead.copyWith(color: muted ? ds.colors.label2 : ds.colors.label);
    return Padding(
      padding: EdgeInsets.only(top: heading ? DsSize.s16 : DsSize.s4, bottom: DsSize.s4),
      child: Text(text, style: style),
    );
  }
}

/// A monospaced block on a Learn page (paper templates, worked examples),
/// always left-to-right, scrolling sideways when wide.
class PinCodeBlock extends StatelessWidget {
  const PinCodeBlock(this.text, {super.key, this.identifier});

  final String text;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Semantics(
      identifier: identifier,
      container: identifier != null,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: DsSize.s8),
          padding: const EdgeInsets.all(DsPinSize.codePad),
          decoration: BoxDecoration(
            color: ds.pinCodeFill,
            borderRadius: const BorderRadius.all(DsPinRadius.code),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(text, style: ds.text.monoDataRow),
          ),
        ),
      ),
    );
  }
}

/// One choice of [showPinPicker].
@immutable
class PinChoice<T> {
  const PinChoice(this.value, this.label, {this.identifier});
  final T value;
  final String label;
  final String? identifier;
}

/// A picker (R13: a sheet of option rows with a checkmark on the current
/// one, e.g. Length). Returns the chosen value, null when dismissed.
Future<T?> showPinPicker<T>({
  required BuildContext context,
  required PinSession session,
  required String title,
  required List<PinChoice<T>> choices,
  required T selected,
  String? footer,
}) {
  return showPinSheet<T>(
    context: context,
    session: session,
    builder: (context) {
      final ds = Ds.of(context);
      return PinSurface(
        onPage: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              namesRoute: true,
              child: Text(title, style: ds.text.title3),
            ),
            const SizedBox(height: DsSize.s12),
            Builder(
              builder: (context) => PinGroup(children: [
                for (final c in choices)
                  OptionRow(
                    label: c.label,
                    chosen: c.value == selected,
                    identifier: c.identifier,
                    padding: PinGroup.rowPadding(context),
                    onTap: () => Navigator.of(context).pop(c.value),
                  ),
              ]),
            ),
            if (footer != null) ...[
              const SizedBox(height: DsSize.s8),
              Text(footer,
                  style: ds.text.footnote.copyWith(color: ds.colors.label2)),
            ],
          ],
        ),
      );
    },
  );
}

/// The PIN tools' confirmation alert (§5.19: no default, never OK/Yes/No):
/// Cancel and the named action, side by side (stacked when long). `true`
/// only when [confirmLabel] is chosen; every full wipe closes it (false).
/// It opens in the half of the unfolded Duo given by [anchorPoint] (window
/// point), by default the half that holds [context].
Future<bool> showPinAlert({
  required BuildContext context,
  required PinSession session,
  required String title,
  String? body,
  required String confirmLabel,
  required String confirmId,
  required String cancelId,
  bool destructive = true,
  Offset? anchorPoint,
}) async {
  final l = AppLocalizations.of(context)!;
  final ds = Ds.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  BuildContext? alertContext;
  final unregister = _registerRoute(session, () => alertContext!);
  session.touch();
  // The keyboard goes while the alert is up, and the page does not hand
  // focus back to a field the answer may wipe.
  FocusManager.instance.primaryFocus?.unfocus();
  final chosen = await navigator
      .push<bool>(RawDialogRoute<bool>(
        barrierDismissible: false,
        barrierColor: ds.colors.scrim,
        anchorPoint: anchorPoint ?? pinAnchorPoint(context),
        transitionDuration:
            reduce ? DsMotion.reducedFade : const Duration(milliseconds: 250),
        pageBuilder: (context, _, __) {
          alertContext = context;
          return themes.wrap(_PinAlert(
            title: title,
            body: body,
            cancelLabel: l.cancel,
            confirmLabel: confirmLabel,
            destructive: destructive,
            cancelId: cancelId,
            confirmId: confirmId,
          ));
        },
        transitionBuilder: (context, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ))
      .whenComplete(unregister);
  return chosen ?? false;
}

class _PinAlert extends StatelessWidget {
  const _PinAlert({
    required this.title,
    required this.body,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.destructive,
    required this.cancelId,
    required this.confirmId,
  });

  final String title;
  final String? body;
  final String cancelLabel, confirmLabel;
  final bool destructive;
  final String cancelId, confirmId;

  static const double _width = 300;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    Widget button(String label, String id, bool value, {bool danger = false}) =>
        DsButton.neutral(
          label: label,
          height: 48,
          destructive: danger,
          semanticsIdentifier: id,
          onPressed: () => Navigator.of(context).pop(value),
        );
    final cancel = button(cancelLabel, cancelId, false);
    final confirm =
        button(confirmLabel, confirmId, true, danger: destructive);
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(DsSize.s20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _width),
            child: Material(
              type: MaterialType.transparency,
              child: DecoratedBox(
                decoration:
                    BoxDecoration(color: c.page, borderRadius: DsRadius.alertAll),
                child: Padding(
                  padding: const EdgeInsets.all(DsSize.s20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          header: true,
                          namesRoute: true,
                          child: Text(title, style: ds.text.headline),
                        ),
                        if (body != null) ...[
                          const SizedBox(height: DsSize.s8),
                          Text(body!,
                              style:
                                  ds.text.subhead.copyWith(color: c.label2)),
                        ],
                        const SizedBox(height: DsSize.s20),
                        LayoutBuilder(builder: (context, box) {
                          final scale = MediaQuery.textScalerOf(context).scale(1);
                          final stacked = scale > 1.3 ||
                              cancelLabel.length + confirmLabel.length > 22;
                          if (stacked) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [confirm, const SizedBox(height: 8), cancel],
                            );
                          }
                          return Row(children: [
                            Expanded(child: cancel),
                            const SizedBox(width: 8),
                            Expanded(child: confirm),
                          ]);
                        }),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs [body] after a short `selection` haptic (segmented, pickers).
void pinSelection(VoidCallback body) {
  unawaited(HapticFeedback.selectionClick());
  body();
}
