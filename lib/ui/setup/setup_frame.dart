// The frame every Setup step sits in (DESIGN.md §8.3, §9.3 B17–B22, B38,
// B46): the phone's nav row, the cover's strip column, the spread's steps
// page | form page, the Stand / Desk column split by the fold. A step gives
// its header, body and one primary (R1); the frame places them per frame and
// lets the primary ride 12 above the keyboard.
//
// Setup is shown outside the signed-in shell, so it draws its own strip.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/ds.dart';
import '../../theme/ds_setup.dart';
import '../frame.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/nav.dart';
import '../kit/rows.dart' show MiddleEllipsisText;
import '../kit/surface.dart';

/// The four stages "STEP n OF 4" counts (§8.3).
enum SetupStage { server, account, twoStep, biometric }

/// Where the flow is, for the spread's step list (B46).
@immutable
class SetupProgress {
  const SetupProgress({
    required this.current,
    required this.biometricLabel,
    this.serverHost,
  });

  /// Null on Welcome: nothing started yet.
  final SetupStage? current;

  /// "Touch ID" / "Face ID" / "Fingerprint" (R12).
  final String biometricLabel;

  /// Shown beside a finished Server step ("vault.example.com").
  final String? serverHost;
}

/// What every step shares, supplied by the Setup screen.
@immutable
class SetupChrome {
  const SetupChrome({
    this.onBack,
    this.onLanguage,
    this.progress,
    this.version,
    this.onVersionTap,
  });

  /// Back (glass circle / strip item); null on Welcome.
  final VoidCallback? onBack;

  /// Opens the language menu under [button] (Welcome only, `globe`).
  final void Function(BuildContext button)? onLanguage;

  /// The spread's step list; null shows the app's name only.
  final SetupProgress? progress;

  /// "1.2.0 (42)"; empty hides the version line.
  final String? version;

  /// Five taps within 2 s open the runtime demo (testers).
  final VoidCallback? onVersionTap;
}

/// True inside the spread's right page (`page` surface): fields use the
/// `control` fill and groups are ruled rows instead of boxes (§5.15).
class SetupSurface extends InheritedWidget {
  const SetupSurface({super.key, required this.onPage, required super.child});

  final bool onPage;

  static bool onPageOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SetupSurface>()?.onPage ??
      false;

  @override
  bool updateShouldNotify(SetupSurface old) => old.onPage != onPage;
}

/// The inset of rows, their headers and footers: 16 inside a box on
/// ground, 0 on page where the rows are ruled across the content (B46: the
/// "EMAIL" caption lines up with its field).
double setupInset(BuildContext context) =>
    SetupSurface.onPageOf(context) ? 0 : DsSize.s16;

/// A section header with the surface's inset (§5.14).
class SetupHeader extends StatelessWidget {
  const SetupHeader(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      SectionHeader(text, inset: setupInset(context));
}

/// A section footer with the surface's inset (§5.14).
class SetupFooter extends StatelessWidget {
  const SetupFooter(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      SectionFooter(text, inset: setupInset(context));
}

/// A group of rows: a box on ground, ruled rows on page (§5.15). The
/// hairlines start at the rows' text: the surface's inset plus [leading]
/// (a row's leading tile and its gap).
class SetupGroup extends StatelessWidget {
  const SetupGroup({super.key, required this.children, this.leading = 0});

  final List<Widget> children;
  final double leading;

  @override
  Widget build(BuildContext context) {
    final indent = setupInset(context) + leading;
    return SetupSurface.onPageOf(context)
        ? RuledRows(dividerIndent: indent, children: children)
        : InsetBox(dividerIndent: indent, children: children);
  }
}

/// A status line under a field or group: glyph 14 + `footnote` (§5.17):
/// `octagon.x` `danger` for errors, announced when it appears.
class SetupLine extends StatelessWidget {
  const SetupLine({
    super.key,
    required this.text,
    required this.glyph,
    required this.color,
    this.textColor,
    this.live = false,
    this.identifier,
  });

  /// An error line (`octagon.x`, `danger`).
  factory SetupLine.error(BuildContext context, String text,
          {String? identifier}) =>
      SetupLine(
        text: text,
        glyph: AppGlyph.octagonX,
        color: Ds.of(context).colors.danger,
        live: true,
        identifier: identifier,
      );

  final String text;
  final AppGlyph glyph;
  final Color color;

  /// Defaults to [color].
  final Color? textColor;
  final bool live;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Semantics(
      liveRegion: live,
      identifier: identifier,
      container: identifier != null,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Glyph(glyph, size: DsSetupSize.lineGlyph, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: ds.text.footnote.copyWith(color: textColor ?? color)),
        ),
      ]),
    );
  }
}

/// One Setup step in the current frame.
class SetupFrame extends StatelessWidget {
  const SetupFrame({
    super.key,
    required this.chrome,
    required this.body,
    this.lead = const [],
    this.stepLabel,
    this.title,
    this.subtitle,
    this.pageTitle,
    this.primary,
    this.status,
    this.showVersion = false,
  });

  final SetupChrome chrome;

  /// Above the step header (Welcome: banner, mark, name).
  final List<Widget> lead;

  /// "Step 1 of 4" (drawn in caps).
  final String? stepLabel;

  /// `title1` ("Choose your server").
  final String? title;

  /// `subhead` `label2` ("Where your Bitwarden account lives.").
  final String? subtitle;

  /// A pushed page's title (B19 "Client certificate"): the nav row's
  /// `headline` on the phone, a `title3` heading elsewhere.
  final String? pageTitle;

  /// The step's content after the header.
  final List<Widget> body;

  /// The one primary (R1), already built ([DsButton.primary]).
  final Widget? primary;

  /// A line by the primary (sign-in progress).
  final Widget? status;

  /// The 5-tap version line above the primary (Welcome).
  final bool showVersion;

  @override
  Widget build(BuildContext context) {
    final g = FrameGeometry.fromContext(context);
    return Material(
      type: MaterialType.transparency,
      child: switch (g.frame) {
        UiFrame.phone => _phone(context, g),
        UiFrame.cover => _cover(context, g),
        UiFrame.spread => _spread(context, g),
        UiFrame.stand || UiFrame.desk => _stand(context, g),
      },
    );
  }

  // ── Pieces ──

  /// [gap]: from the subtitle to the form (16; 24 on the spread's right
  /// page, B46: subhead 88–108, first caps 132).
  List<Widget> _header(Ds ds, {double gap = DsSize.s16}) {
    final c = ds.colors;
    return [
      if (stepLabel != null) ...[
        Text(stepLabel!.toUpperCase(),
            style: ds.text.caps.copyWith(color: c.label2)),
        const SizedBox(height: DsSize.s8),
      ],
      if (title != null)
        Semantics(
          header: true,
          child: Text(title!, style: ds.text.title1.copyWith(color: c.label)),
        ),
      if (subtitle != null) ...[
        const SizedBox(height: DsSize.s4),
        Text(subtitle!, style: ds.text.subhead.copyWith(color: c.label2)),
      ],
      if (stepLabel != null || title != null || subtitle != null)
        SizedBox(height: gap),
    ];
  }

  Widget _scroll(Ds ds, EdgeInsets padding,
          {List<Widget> before = const [], double headerGap = DsSize.s16}) =>
      SingleChildScrollView(
        padding: padding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...before,
            ...lead,
            ..._header(ds, gap: headerGap),
            ...body
          ],
        ),
      );

  Widget _version(Ds ds,
      {TextAlign align = TextAlign.center, bool mono = false}) {
    final v = chrome.version ?? '';
    if (v.isEmpty) return const SizedBox.shrink();
    final c = ds.colors;
    // A full-width strip: the 5-tap gesture was hard to hit on the text.
    // VoiceOver reads the version; the testers' gesture stays unannounced.
    return Semantics(
      identifier: 'text_app_version',
      container: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: chrome.onVersionTap,
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(minHeight: DsSetupSize.versionStrip),
          child: Align(
            alignment: align == TextAlign.center
                ? Alignment.center
                : AlignmentDirectional.centerStart,
            child: Text(v,
                textAlign: align,
                textDirection: TextDirection.ltr,
                style: (mono ? ds.text.monoDataRow : ds.text.footnote)
                    .copyWith(color: c.label2)),
          ),
        ),
      ),
    );
  }

  /// The bottom of a column: version, status and primary, 12 above the
  /// keyboard or 8 above the home indicator.
  List<Widget> _foot(BuildContext context, Ds ds, EdgeInsets side,
      {required bool keyboard, required double gap}) {
    return [
      if (showVersion && !keyboard) _version(ds),
      if (status != null)
        Padding(
          padding: side.copyWith(top: DsSize.s8, bottom: DsSize.s8),
          child: status,
        )
      else if (primary != null)
        const SizedBox(height: DsSize.s8),
      if (primary != null) Padding(padding: side, child: primary),
      SizedBox(height: gap),
    ];
  }

  double _gap(BuildContext context) {
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final pad = MediaQuery.paddingOf(context).bottom;
    if (kb > 0) return kb + DsSetupSize.keyboardGap;
    return math.max(pad + DsSetupSize.bottomGap, DsSize.s16);
  }

  Widget _languageCircle(AppLocalizations l,
          {double size = DsSize.glassCircle}) =>
      Builder(
        builder: (button) => GlassCircle(
          glyph: AppGlyph.globe,
          semanticLabel: l.stripLanguage,
          semanticsIdentifier: 'btn_language',
          size: size,
          onPressed: () => chrome.onLanguage!(button),
        ),
      );

  Widget _backCircle(AppLocalizations l, {double size = DsSize.glassCircle}) =>
      GlassCircle(
        glyph: AppGlyph.chevronBackward,
        semanticLabel: l.stripBack,
        semanticsIdentifier: 'btn_back',
        size: size,
        onPressed: chrome.onBack,
      );

  List<Widget> _stripItems(AppLocalizations l) => [
        if (chrome.onBack != null)
          StripItem(
            glyph: AppGlyph.chevronBackward,
            label: l.stripBack,
            identifier: 'btn_back',
            onTap: chrome.onBack,
          ),
        if (chrome.onLanguage != null)
          Builder(
            builder: (button) => StripItem(
              glyph: AppGlyph.globe,
              label: l.stripLanguage,
              identifier: 'btn_language',
              onTap: () => chrome.onLanguage!(button),
            ),
          ),
      ];

  Widget _pageHeading(Ds ds, EdgeInsets padding) => Padding(
        padding: padding,
        child: Semantics(
          header: true,
          child: Text(pageTitle!,
              style: ds.text.title3.copyWith(color: ds.colors.label)),
        ),
      );

  // ── iPhone (PH): nav row, one column, primary at the bottom ──

  Widget _phone(BuildContext context, FrameGeometry g) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final pad = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    const side = EdgeInsets.symmetric(horizontal: DsSize.marginCompact);
    final hasNav =
        chrome.onBack != null || chrome.onLanguage != null || pageTitle != null;
    return ColoredBox(
      color: c.ground,
      child: MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        child: Padding(
          padding: EdgeInsets.only(left: pad.left, right: pad.right),
          // Phones in landscape and short wide windows: one column of at
          // most 560, centred (RD-30a keeps the compact layout there).
          child: Center(
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: DsSetupSize.standColumn),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: pad.top),
                    SizedBox(
                      height: DsSetupSize.navRow,
                      child: hasNav
                          ? NavigationToolbar(
                              leading: chrome.onBack == null
                                  ? null
                                  : Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                          start: DsSize.marginCompact),
                                      child: _backCircle(l),
                                    ),
                              middle: pageTitle == null
                                  ? null
                                  : Semantics(
                                      header: true,
                                      child: Text(pageTitle!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: ds.text.headline
                                              .copyWith(color: c.label)),
                                    ),
                              trailing: chrome.onLanguage == null
                                  ? null
                                  : Padding(
                                      padding: const EdgeInsetsDirectional.only(
                                          end: DsSize.marginCompact),
                                      child: _languageCircle(l),
                                    ),
                            )
                          : null,
                    ),
                    Expanded(
                      child: _scroll(
                          ds,
                          const EdgeInsets.fromLTRB(DsSize.marginCompact,
                              DsSize.s16, DsSize.marginCompact, DsSize.s16)),
                    ),
                    ..._foot(context, ds, side,
                        keyboard: keyboard, gap: _gap(context)),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  // ── Duo cover (OUT): 375 of content, Back in the strip's top lane ──

  Widget _cover(BuildContext context, FrameGeometry g) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final gap = _gap(context);
    const side = EdgeInsets.symmetric(horizontal: DsSize.marginCompact);
    final column =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (pageTitle != null)
        _pageHeading(
            ds,
            const EdgeInsets.fromLTRB(
                DsSize.marginCompact, DsSize.s12, DsSize.marginCompact, 0)),
      Expanded(
        child: _scroll(
            ds,
            const EdgeInsets.fromLTRB(DsSize.marginCompact, DsSize.s12,
                DsSize.marginCompact, DsSize.s16)),
      ),
      ..._foot(context, ds, side, keyboard: keyboard, gap: gap),
    ]);
    return ColoredBox(
      color: c.ground,
      child: Stack(children: [
        Positioned.fromRect(
          rect:
              Rect.fromLTRB(g.content.left, 0, g.content.right, g.size.height),
          child: _bare(context, column),
        ),
        Positioned.fromRect(
          rect: g.strip!,
          child: _StripLane(top: g.stripTop, items: _stripItems(l)),
        ),
      ]),
    );
  }

  /// [child] without the window's insets (its rect already avoids them).
  Widget _bare(BuildContext context, Widget child) => MediaQuery.removePadding(
        context: context,
        removeTop: true,
        removeBottom: true,
        removeLeft: true,
        removeRight: true,
        child: child,
      );

  // ── Duo spread (INL): steps | form, primary trailing ──

  Widget _spread(BuildContext context, FrameGeometry g) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final left = g.left!;
    final right = g.right!;
    final pad = MediaQuery.paddingOf(context);
    final bottom = g.size.height - pad.bottom;
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    // The pages end above the home-indicator inset already.
    final gap = kb > 0
        ? math.max(kb - pad.bottom, 0) + DsSetupSize.keyboardGap
        : DsSetupSize.bottomGap;
    // Right page content x 511–851 (§3.5): 16 from the fold band (36 from
    // the fold line at the 40 pt band; more when UIKit measures a wider
    // division), 16 from the strip. The page itself starts at the line.
    final sideLtr = EdgeInsets.only(
        left: g.fold!.right + DsSize.s16 - right.left, right: DsSize.s16);
    // B46: 200 wide (growing with the text size up to 340), trailing.
    final primaryWidth = math.min(DsButton.primaryMaxWidth,
        MediaQuery.textScalerOf(context).scale(DsSetupSize.spreadPrimary));
    final primaryBox = primary == null
        ? null
        : Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SizedBox(width: primaryWidth, child: primary),
          );
    final rightPage = SetupSurface(
      onPage: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (pageTitle != null)
          _pageHeading(ds, sideLtr.copyWith(top: DsSize.s24)),
        Expanded(
          child: _scroll(
              ds,
              sideLtr.copyWith(
                  top: pageTitle == null ? DsSize.s24 : DsSize.s16,
                  bottom: DsSize.s16),
              headerGap: DsSize.s24),
        ),
        if (status != null)
          Padding(padding: sideLtr.copyWith(bottom: DsSize.s8), child: status),
        if (primaryBox != null) Padding(padding: sideLtr, child: primaryBox),
        SizedBox(height: gap),
      ]),
    );
    return ColoredBox(
      color: c.page,
      child: Stack(children: [
        Positioned.fromRect(
          rect: Rect.fromLTRB(0, 0, left.right, g.size.height),
          child: ColoredBox(color: c.ground),
        ),
        // Left page content x 20–435 (§3.5): 20 from the fold's band.
        Positioned.fromRect(
          rect: Rect.fromLTRB(
              left.left, 0, math.min(left.right, g.fold!.left), bottom),
          child: _bare(
              context,
              _SpreadSteps(
                  chrome: chrome,
                  version: _version(ds, align: TextAlign.start, mono: true))),
        ),
        Positioned.fromRect(
          rect: Rect.fromLTRB(right.left, 0, right.right, bottom),
          child: _bare(context, rightPage),
        ),
        Positioned.fromRect(
          rect: g.strip!,
          child: ColoredBox(
            color: c.page,
            child: _StripLane(top: 64, items: _stripItems(l)),
          ),
        ),
      ]),
    );
  }

  // ── Duo Stand / Desk (INP, DESK): one centred column split by the fold ──

  Widget _stand(BuildContext context, FrameGeometry g) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final fold = g.fold!;
    final pad = MediaQuery.paddingOf(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final width = g.size.width;
    final barTop = pad.top;
    const barH = DsSetupSize.standBar;
    final columnW =
        math.min(DsSetupSize.standColumn, width - 2 * DsSize.marginStand);
    final x0 = (width - columnW) / 2;
    final bottomEdge = g.size.height - math.max(pad.bottom, kb);

    final bar = Padding(
      padding: const EdgeInsets.symmetric(horizontal: DsSize.marginStand),
      child: Row(children: [
        if (chrome.onBack != null) ...[
          _backCircle(l, size: DsSize.glassCircleStand),
          const SizedBox(width: DsSize.s12),
        ],
        Expanded(
          child: pageTitle == null
              ? const SizedBox.shrink()
              : Semantics(
                  header: true,
                  child: Text(pageTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ds.text.title3.copyWith(color: c.label)),
                ),
        ),
        if (chrome.onLanguage != null)
          _languageCircle(l, size: DsSize.glassCircleStand),
      ]),
    );

    // The primary sits just below the fold, above the keyboard; when the
    // keyboard leaves no room there, it rides 12 above it at the foot of
    // the read zone instead (never in the fold band).
    final kbTop = g.size.height - kb;
    final primaryBelow = kb == 0 ||
        kbTop - DsSetupSize.keyboardGap - DsSize.button - DsSize.s16 >=
            fold.bottom;
    final primaryBox = primary == null
        ? null
        : Align(
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(maxWidth: DsButton.primaryMaxWidth),
              child: primary,
            ),
          );
    final scroll =
        _scroll(ds, const EdgeInsets.only(top: DsSize.s8, bottom: DsSize.s16));
    final readZone = primaryBelow
        ? scroll
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: scroll),
            if (status != null)
              Padding(
                padding: const EdgeInsets.only(bottom: DsSize.s8),
                child: status,
              ),
            if (primaryBox != null) primaryBox,
            const SizedBox(height: DsSetupSize.keyboardGap),
          ]);
    final progress = chrome.progress;
    final decideZone = SingleChildScrollView(
      padding: const EdgeInsets.only(top: DsSize.s16, bottom: DsSize.s16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (primaryBelow && primaryBox != null) primaryBox,
        if (primaryBelow && status != null) ...[
          const SizedBox(height: DsSize.s8),
          status!,
        ],
        if (progress != null && kb == 0) ...[
          const SizedBox(height: DsSize.s24),
          SetupStepsList(progress: progress),
        ],
        if (showVersion && kb == 0) ...[
          const SizedBox(height: DsSize.s16),
          _version(ds),
        ],
      ]),
    );

    return ColoredBox(
      color: c.ground,
      child: Stack(children: [
        Positioned(
          top: barTop,
          left: 0,
          right: 0,
          height: barH,
          child: bar,
        ),
        Positioned.fromRect(
          // A keyboard taller than the decide zone also cuts the read zone.
          rect: Rect.fromLTRB(x0, barTop + barH, x0 + columnW,
              math.max(barTop + barH, math.min(fold.top, kbTop))),
          child: _bare(
            context,
            Stack(children: [
              Positioned.fill(child: readZone),
              // What the fold cuts fades out (§0.2: a 24 pt fade).
              if (primaryBelow)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ScrollEdge(background: c.ground, height: DsSize.s24),
                ),
            ]),
          ),
        ),
        if (bottomEdge > fold.bottom)
          Positioned.fromRect(
            rect: Rect.fromLTRB(x0, fold.bottom, x0 + columnW, bottomEdge),
            child: _bare(context, decideZone),
          ),
      ]),
    );
  }
}

/// The strip's top lane (§4.2, §4.3): glass items stacked from [top].
class _StripLane extends StatelessWidget {
  const _StripLane({required this.top, required this.items});

  final double top;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: Column(children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: DsSize.s8),
              items[i],
            ],
          ]),
        ),
      ]);
}

/// The spread's left page (B46): mark 40, `title2` name, tagline, the step
/// list and the version line at the foot.
class _SpreadSteps extends StatelessWidget {
  const _SpreadSteps({required this.chrome, required this.version});

  final SetupChrome chrome;
  final Widget version;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final progress = chrome.progress;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(DsSize.marginSpreadLeft,
              DsSize.s24, DsSize.marginSpreadLeft, DsSize.s16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: AppMark(size: DsSetupSize.markSpread),
            ),
            const SizedBox(height: DsSize.s12),
            Text(l.appTitle, style: ds.text.title2.copyWith(color: c.label)),
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints:
                    const BoxConstraints(maxWidth: DsSetupSize.spreadTagline),
                child: Text(l.setupUiTagline,
                    style: ds.text.subhead.copyWith(color: c.label2)),
              ),
            ),
            if (progress != null) ...[
              const SizedBox(height: DsSize.s32),
              SetupStepsList(progress: progress),
            ],
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(
            DsSize.marginSpreadLeft, 0, DsSize.marginSpreadLeft, DsSize.s8),
        child: version,
      ),
    ]);
  }
}

/// The four steps as rows (B46): done = `circle.check` `success`, current
/// = filled `tint` dot on `selectWash` with a `tint` label, to come =
/// hollow `label2` ring. Not buttons.
class SetupStepsList extends StatelessWidget {
  const SetupStepsList({super.key, required this.progress});

  final SetupProgress progress;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final current = progress.current;
    final labels = {
      SetupStage.server: l.serverSection,
      SetupStage.account: l.accountSection,
      SetupStage.twoStep: l.setupUiStepTwoStep,
      SetupStage.biometric: progress.biometricLabel,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final stage in SetupStage.values)
          _StepRow(
            label: labels[stage]!,
            state: current == null || stage.index > current.index
                ? _StepState.toCome
                : stage == current
                    ? _StepState.current
                    : _StepState.done,
            trailing: stage == SetupStage.server ? progress.serverHost : null,
          ),
      ],
    );
  }
}

enum _StepState { done, current, toCome }

class _StepRow extends StatelessWidget {
  const _StepRow({required this.label, required this.state, this.trailing});

  final String label;
  final _StepState state;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final Widget marker = switch (state) {
      _StepState.done =>
        Glyph(AppGlyph.circleCheck, size: 17, color: c.success),
      _StepState.current => Container(
          width: DsSetupSize.stepDot,
          height: DsSetupSize.stepDot,
          decoration:
              BoxDecoration(color: c.tint, borderRadius: dsStepDotRadius),
        ),
      _StepState.toCome => Container(
          width: DsSetupSize.stepDot,
          height: DsSetupSize.stepDot,
          decoration: BoxDecoration(
            borderRadius: dsStepDotRadius,
            border: Border.all(color: c.label2, width: DsSetupSize.stepRing),
          ),
        ),
    };
    final color = switch (state) {
      _StepState.done => c.label,
      _StepState.current => c.tint,
      _StepState.toCome => c.label2,
    };
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: DsSetupSize.stepRow),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(
            start: DsSize.s16, end: DsSize.s12),
        child: Row(children: [
          SizedBox(width: DsSetupSize.stepMarker, child: Center(child: marker)),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(label, style: ds.text.body.copyWith(color: color)),
            ),
          ),
          if (trailing != null && state == _StepState.done) ...[
            const SizedBox(width: DsSize.s8),
            // At the row's trailing end (B46), sharing the width with the
            // label.
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: MiddleEllipsisText(trailing!,
                    style: ds.text.monoDataRow.copyWith(color: c.label2)),
              ),
            ),
          ],
        ]),
      ),
    );
    return Semantics(
      container: true,
      selected: state == _StepState.current,
      label: switch (state) {
        _StepState.done => l.setupUiStepDone(label),
        _StepState.current => l.setupUiStepCurrent(label),
        _StepState.toCome => label,
      },
      excludeSemantics: true,
      child: state == _StepState.current
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: c.selectWash,
                borderRadius: DsRadius.wellAll,
              ),
              child: row,
            )
          : row,
    );
  }
}
