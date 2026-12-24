/// The design tokens of "Cover & Signal" (docs/design/DESIGN.md §3): one
/// look in Dark (default) and Light, each with an Increase Contrast variant.
/// Widgets read them with [Ds.of]. Nothing outside `lib/theme/` may hold a
/// colour, radius, font-size or shadow literal (test/theme/token_lint_test).
library;

import 'package:flutter/material.dart';

import 'glyphs.dart';

export 'glyphs.dart';

/// The bundled monospaced family (JetBrains Mono, variable 100–800).
const String kDsMono = 'JetBrains Mono';

/// The colour roles of §3.1.
@immutable
class DsColors {
  const DsColors({
    required this.ground,
    required this.page,
    required this.control,
    required this.controlPressed,
    required this.field,
    required this.well,
    required this.wellEdge,
    required this.separator,
    required this.label,
    required this.label2,
    required this.label3,
    required this.tint,
    required this.approve,
    required this.approvePressed,
    required this.approveTrack,
    required this.onApprove,
    required this.success,
    required this.caution,
    required this.danger,
    required this.cautionWash,
    required this.dangerWash,
    required this.successWash,
    required this.selectWash,
    required this.timerFill,
    required this.timerEdge,
    required this.switchOn,
    required this.switchThumb,
    required this.badge,
    required this.onBadge,
    required this.scrim,
    required this.camera,
    required this.cameraRing,
    required this.homeIndicator,
  });

  /// Screen base, lists, left page, Stand bottom half.
  final Color ground;

  /// Verify, details, right page, Stand top half, boxes on ground, sheets.
  final Color page;
  final Color control;
  final Color controlPressed;

  /// A field placed directly on ground (= page).
  final Color field;

  /// Phrase wells, recessed into page.
  final Color well;
  final Color wellEdge;
  final Color separator;
  final Color label;

  /// Secondary text, placeholders, numerals (≥ 4.77:1 on every surface).
  final Color label2;

  /// Disabled glyphs only, never readable text.
  final Color label3;

  /// Selection, active tab, links, focus ring, Touch ID cue.
  final Color tint;

  /// Approve fill and the one primary per Setup/Lock step.
  final Color approve;
  final Color approvePressed;

  /// The track under the arming sweep.
  final Color approveTrack;

  /// Text and glyphs on [approve].
  final Color onApprove;
  final Color success;
  final Color caution;
  final Color danger;
  final Color cautionWash;
  final Color dangerWash;
  final Color successWash;

  /// Selected list row on the inner display.
  final Color selectWash;
  final Color timerFill;

  /// 1 pt edge of the countdown capsule (Light only; transparent in Dark).
  final Color timerEdge;
  final Color switchOn;
  final Color switchThumb;
  final Color badge;
  final Color onBadge;

  /// Behind sheets, alerts and action sheets.
  final Color scrim;

  /// The Duo cover's camera circle in the strip.
  final Color camera;
  final Color cameraRing;
  final Color homeIndicator;
}

/// The signal tiles of §3.2: risk now, past outcomes and time.
enum SignalKind {
  /// Seen before (L0), calm status, app facts.
  neutral(AppGlyph.shieldCheck),

  /// New IP (L1).
  caution(AppGlyph.triangleExclamation),

  /// Several requests at once.
  pace(AppGlyph.rectangleStack),

  /// Denied here before (L2), account under attack.
  danger(AppGlyph.octagonX),

  /// Outcome: approved.
  approved(AppGlyph.circleCheck),

  /// Outcome: denied.
  denied(AppGlyph.circleX),

  /// Expired / no longer pending.
  time(AppGlyph.hourglass);

  const SignalKind(this.glyph);
  final AppGlyph glyph;
}

/// Fill and glyph colour of one signal tile.
typedef TileColors = ({Color fill, Color glyph});

/// The glass of §3.3 (only on controls).
@immutable
class DsGlass {
  const DsGlass({
    required this.fill,
    required this.edge,
    required this.shadow,
    required this.highlight,
    required this.lozenge,
    required this.solidFill,
    required this.solidEdge,
  });

  final Color fill;
  final Color edge;
  final List<BoxShadow> shadow;

  /// The 1 pt inner top highlight.
  final Color highlight;

  /// The selected item's lozenge inside glass.
  final Color lozenge;

  /// Reduce Transparency: glass becomes [solidFill] with a [solidEdge].
  final Color solidFill;
  final Color solidEdge;

  static const double blurSigma = 10; // CSS blur(20px) ≈ sigma 10
  static const double saturation = 1.6;
}

/// The type of §3.4. Sizes are iOS points; the text scaler applies on top.
@immutable
class DsType {
  DsType(this.c, {this.chinese = false});

  final DsColors c;

  /// Chinese: line height × 1.4 on body, subhead and footnote.
  final bool chinese;

  static const List<String> _fallback = ['.SF UI Text', 'Roboto'];

  TextStyle _sans(double size, double line, FontWeight w, double track,
          {bool tall = false}) =>
      TextStyle(
        fontSize: size,
        height: (line / size) * (tall && chinese ? 1.4 : 1),
        fontWeight: w,
        letterSpacing: track,
        color: c.label,
        leadingDistribution: TextLeadingDistribution.even,
        fontFamilyFallback: _fallback,
      );

  /// A JetBrains Mono style at [weight] (variable axis).
  TextStyle mono(double size, double line, FontWeight weight,
          {double track = 0, bool tabular = false}) =>
      TextStyle(
        fontFamily: kDsMono,
        fontSize: size,
        height: line / size,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
        letterSpacing: track,
        color: c.label,
        leadingDistribution: TextLeadingDistribution.even,
      );

  // Tracking: Apple's SF Pro values for each size (the Inter values of the
  // mockups stand in for these).
  late final TextStyle title1 = _sans(28, 34, FontWeight.w700, 0.38);
  late final TextStyle title2 = _sans(22, 28, FontWeight.w700, -0.26);
  late final TextStyle title3 = _sans(20, 25, FontWeight.w600, -0.45);
  late final TextStyle headline = _sans(17, 22, FontWeight.w600, -0.43);
  late final TextStyle body =
      _sans(17, 22, FontWeight.w400, -0.43, tall: true);
  late final TextStyle subhead =
      _sans(15, 20, FontWeight.w400, -0.23, tall: true);
  late final TextStyle subheadStrong =
      _sans(15, 20, FontWeight.w600, -0.23, tall: true);
  late final TextStyle footnote =
      _sans(13, 18, FontWeight.w400, -0.08, tall: true);
  late final TextStyle footnoteStrong =
      _sans(13, 18, FontWeight.w600, -0.08, tall: true);

  /// Section headers ("WAITING · 3"); the caller upper-cases the text.
  late final TextStyle caps = _sans(13, 18, FontWeight.w600, 0.5);
  late final TextStyle caption2 = _sans(11, 13, FontWeight.w500, 0.06);
  late final TextStyle badgeNumeral = _sans(11, 13, FontWeight.w700, 0.06);

  /// Lock-screen style big time (Live Activity board only; unused in app).
  late final TextStyle monoNumeral = mono(13, 18, FontWeight.w500);
  late final TextStyle monoData = mono(15, 20, FontWeight.w500);
  late final TextStyle monoDataRow = mono(13, 18, FontWeight.w500);
  late final TextStyle monoDataStrong = mono(15, 20, FontWeight.w600);
  late final TextStyle monoTyped = mono(17, 22, FontWeight.w500);
  late final TextStyle monoTimer =
      mono(15, 20, FontWeight.w600, tabular: true);
  late final TextStyle monoTimerSmall =
      mono(13, 18, FontWeight.w600, tabular: true);
  late final TextStyle monoPin =
      mono(34, 41, FontWeight.w600, track: 2, tabular: true);
  late final TextStyle monoPinSpread =
      mono(40, 48, FontWeight.w600, track: 2, tabular: true);
  late final TextStyle monoCode = mono(28, 34, FontWeight.w600);

  /// Phrase words: 22/28 · 24/30 · 28/34 · 30/36 (§5.5 auto-fit).
  TextStyle monoPhrase(double size) => mono(
      size,
      switch (size) { >= 30 => 36, >= 28 => 34, >= 24 => 30, _ => 28 },
      FontWeight.w600);

  /// The digit size of the number pad (mockups) — the system keyboard in
  /// the app; kept for the in-app code boxes.
  late final TextStyle keypadDigit = _sans(25, 30, FontWeight.w400, 0);
}

/// Spacing (§3.5, 4-pt grid), sizes and radii (§3.6).
abstract final class DsSize {
  static const double s4 = 4, s8 = 8, s12 = 12, s16 = 16, s20 = 20;
  static const double s24 = 24, s32 = 32, s40 = 40;

  /// Margins.
  static const double marginCompact = 16;
  static const double marginSpreadLeft = 20;
  static const double marginStand = 24;

  /// Rows.
  static const double rowSettings = 44;
  static const double rowSettingsTwoLine = 64;
  static const double rowRequest = 72;
  static const double rowRequestAlso = 60;
  static const double rowHistory = 60;
  static const double hit = 44;

  /// Controls.
  static const double button = 50;
  static const double inlineButton = 36;
  static const double field = 48;
  static const double segmented = 32;
  static const double glassCircle = 44;
  static const double glassCircleStand = 40;
  static const double chip = 22;

  /// "Check now" capsule (§13 A11): 32 visible inside the 44 pt hit.
  static const double checkNow = 32;

  /// The signal card's and the phrase plate's inner side inset (§13 A11).
  static const double cardInset = 14;

  /// The soft edge a list fades out in above the cover's bottom inset.
  static const double coverEdge = 24;
  static const double timerW = 84, timerH = 32;
  static const double timerCompactW = 76, timerCompactH = 28;
  static const double band = 64, bandTwoLine = 82, bandStand = 56;
  static const double bandCompact = 44;
  static const double pace = 36, paceStand = 32;

  /// §5.9 compare-and-type: the pace strip stays while the keyboard's top
  /// edge is at least this far down the window (OUT 418 and PH 538 in
  /// portrait, Stand / Desk 611 keep it); above it (the cover and the
  /// iPhone in landscape, 266 / 232) the band, the field and the dock take
  /// the room.
  static const double typingPaceRoom = 400;

  static const double cell = 56, cellStand = 36;
  static const double hintLine = 18;

  /// Strip (Duo cover / spread). Symbols only, like the system's own apps
  /// on the Duo (owner, 2026-12-22, §13 A8): a 52 circle per item, a
  /// 52×148 tab capsule with three 44×44 items (4 + 3×44 + 2×4 + 4).
  static const double stripItemW = 52, stripItemH = 52;
  static const double stripTabsH = 148;
  static const double stripTabItemW = 44, stripTabItemH = 44;

  /// §4.2 / §13 A8: the strip's top lane holds up to two items 8 apart
  /// (2 × 52 + 8): the room it always keeps above the strip's end.
  static const double stripTopLane = 2 * stripItemH + s8;

  /// iPhone tab bar.
  static const double tabBarW = 360, tabBarH = 62;

  /// Stand top-bar tabs.
  static const double standTabsW = 340, standTabsH = 44;

  /// The fold band: nothing tappable and no text within ±20 of the fold
  /// (±32 in Desk mode).
  static const double foldClear = 20;
  static const double foldClearDesk = 32;
}

abstract final class DsRadius {
  static const Radius well = Radius.circular(12);
  static const Radius box = Radius.circular(16);
  static const Radius sheet = Radius.circular(28);
  static const Radius actionGroup = Radius.circular(20);
  static const Radius cellStand = Radius.circular(10);
  static const Radius skeleton = Radius.circular(6);
  static BorderRadius get skeletonAll => const BorderRadius.all(skeleton);
  static const Radius categoryTile = Radius.circular(7);
  static const Radius widget = Radius.circular(24);

  /// The signal card and the phrase plate on Verify (§13 A11).
  static const Radius card = Radius.circular(20);
  static BorderRadius get cardAll => const BorderRadius.all(card);

  static BorderRadius get wellAll => const BorderRadius.all(well);
  static BorderRadius get boxAll => const BorderRadius.all(box);
  static BorderRadius get sheetTop =>
      const BorderRadius.vertical(top: sheet);
  static BorderRadius get alertAll => const BorderRadius.all(sheet);
  static BorderRadius get actionGroupAll =>
      const BorderRadius.all(actionGroup);

  /// A capsule of [height].
  static BorderRadius capsule(double height) =>
      BorderRadius.all(Radius.circular(height / 2));

  /// Signal tile radius by tile size (§3.2: 28→8, 32→9, 36→10, 48→12).
  static BorderRadius tile(double size) => BorderRadius.all(Radius.circular(
      switch (size) { >= 48 => 12, >= 36 => 10, >= 32 => 9, _ => 8 }));

  /// The app mark's squircle radius (0.225 × size).
  static BorderRadius mark(double size) =>
      BorderRadius.all(Radius.circular(size * 0.225));
}

/// Motion of §3.8: one spring, a few durations.
abstract final class DsMotion {
  /// `appSpring`: response 0.40 s, damping 0.80.
  static const SpringDescription spring =
      SpringDescription(mass: 1, stiffness: 246.74, damping: 25.13);
  static const Duration push = Duration(milliseconds: 350);
  static const Duration rowInsert = Duration(milliseconds: 250);
  static const Duration rowHighlight = Duration(seconds: 1);
  static const Duration signalSettle = Duration(milliseconds: 400);
  static const Duration paneSwap = Duration(milliseconds: 120);
  static const Duration arming = Duration(milliseconds: 500);
  static const Duration unfold = Duration(milliseconds: 400);
  static const Duration standDesk = Duration(milliseconds: 200);
  static const Duration lockReveal = Duration(milliseconds: 700);
  static const Duration cuePulse = Duration(milliseconds: 1200);
  static const Duration reducedFade = Duration(milliseconds: 150);
  static const Duration autoReturn = Duration(milliseconds: 1500);

  /// The unfold slide distance out of the seam.
  static const double unfoldSlide = 24;

  /// Lock reveal blur (CSS 30 px ≈ sigma 15).
  static const double lockBlurSigma = 15;

  /// Skeleton blur under the lock veil (CSS 12 px ≈ sigma 6).
  static const double veilBlurSigma = 6;

  // ── Decorative motion (§13 A10; lib/ui/kit/motion.dart). Never moves a
  // control under the finger and always ends before the 500 ms arming
  // sweep does on Verify. ──

  /// One block's fade-up on entrance.
  static const Duration enter = Duration(milliseconds: 240);

  /// The step between blocks of a staggered entrance.
  static const Duration stagger = Duration(milliseconds: 30);

  /// Blocks past this index enter together (long lists).
  static const int staggerCap = 8;

  /// How far a block rises while it fades in.
  static const double enterRise = 10;

  /// The listening pulse: one ring's travel; two rings, half a period
  /// apart.
  static const Duration pulse = Duration(milliseconds: 2800);

  /// The rings run this many times when the face appears (or the app
  /// starts listening again), then rest: the app often stays open on
  /// Requests, Desk keeps the screen on, and a loop never ends.
  static const int pulseCycles = 3;

  /// How far a ring travels out from the tile's edge.
  static const double pulseReach = 24;

  /// The ring's starting opacity.
  static const double pulseAlpha = 0.32;

  /// Tab lozenge slide.
  static const Duration tabSlide = Duration(milliseconds: 320);

  /// Pop of a newly selected tab symbol / a changed badge / an outcome tile.
  static const Duration pop = Duration(milliseconds: 360);
  static const double popFrom = 0.82;

  /// A page swap: fade through (opacity only, nothing moves).
  static const Duration paneThrough = Duration(milliseconds: 260);

  /// The outcome band (Approved / Denied): wash, tile pop, glyph drawn on.
  static const Duration outcome = Duration(milliseconds: 520);

  /// The masked well turning into the typed word.
  static const Duration reveal = Duration(milliseconds: 220);

  /// The "Listening" glyph breathing while the app listens: one half of
  /// the loop, and the low point.
  static const Duration live = Duration(milliseconds: 1400);
  static const double liveLow = 0.4;

  /// Breaths of the "Listening" glyph after it appears, then it rests at
  /// full opacity (see [pulseCycles]).
  static const int liveBreaths = 4;

  /// A gentle overshoot for slides and pops (no bounce back).
  static const Curve overshoot = Cubic(0.2, 1.25, 0.32, 1);
  static const Curve enterCurve = Cubic(0.16, 1, 0.3, 1);

  /// Compact push / pop (§13 A11): the shared-axis slide of the Flutter
  /// team's `animations` package, over before the 500 ms decision guard.
  static const Duration sharedAxis = Duration(milliseconds: 300);

  /// One turn of the "Check now" arrow while a check runs.
  static const Duration spin = Duration(milliseconds: 900);

  /// After its first [pulseCycles], the listening pulse beats once every
  /// [heartbeat] while the app listens (no frames in between).
  static const Duration heartbeat = Duration(seconds: 8);

  /// A countdown digit rolling to the next one.
  static const Duration roll = Duration(milliseconds: 220);

  /// The type-word field shaking off a wrong word.
  static const Duration shake = Duration(milliseconds: 420);
  static const double shakeReach = 6;

  /// Phrase words come in from this scale (with the entrance fade-up).
  static const double wordFrom = 0.86;

  /// One sweep of the highlight over the loading rows.
  static const Duration shimmer = Duration(milliseconds: 1400);
}

/// Everything at once, as a [ThemeExtension].
@immutable
class Ds extends ThemeExtension<Ds> {
  Ds._(this.brightness, this.highContrast, this.colors, this.glass,
      {bool chinese = false})
      : text = DsType(colors, chinese: chinese);

  /// The tokens for [brightness], optionally with Increase Contrast.
  factory Ds.resolve(Brightness brightness,
          {bool highContrast = false, bool chinese = false}) =>
      _cache.putIfAbsent((brightness, highContrast, chinese), () {
        final dark = brightness == Brightness.dark;
        final c = dark
            ? (highContrast ? _darkIc : _dark)
            : (highContrast ? _lightIc : _light);
        return Ds._(brightness, highContrast, c, dark ? _darkGlass : _lightGlass,
            chinese: chinese);
      });

  static final Map<(Brightness, bool, bool), Ds> _cache = {};

  final Brightness brightness;
  final bool highContrast;
  final DsColors colors;
  final DsGlass glass;
  final DsType text;

  bool get isDark => brightness == Brightness.dark;

  /// The tokens at [context]; outside the app's theme (tests, bare
  /// widgets) the ambient brightness picks Dark or Light.
  static Ds of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<Ds>() ?? Ds.resolve(theme.brightness);
  }

  /// Fill and glyph colour of a signal tile (§3.2).
  TileColors tile(SignalKind kind) {
    final c = colors;
    final neutralFill = isDark ? _hex(0xFF3A3A3C) : c.control;
    final neutralGlyph = isDark ? c.label : _hex(0xFF3A3A3C);
    final onStatus = isDark ? _hex(0xFF000000) : _hex(0xFFFFFFFF);
    return switch (kind) {
      SignalKind.neutral || SignalKind.time =>
        (fill: neutralFill, glyph: neutralGlyph),
      SignalKind.caution || SignalKind.pace => (fill: c.caution, glyph: onStatus),
      SignalKind.danger || SignalKind.denied => (fill: c.danger, glyph: onStatus),
      SignalKind.approved => (fill: c.success, glyph: onStatus),
    };
  }

  /// A neutral glyph tile (non-signal, e.g. PIN tool rows): `control` fill.
  TileColors get glyphTile => (fill: colors.control, glyph: colors.label);

  /// Overlay colour for the lock veil (§5.25: surface at 88 %).
  Color get veil => colors.ground.withValues(alpha: 0.88);

  /// The scroll-edge fade's end colour (§3.3: background at 90 %).
  Color scrollEdge(Color background) => background.withValues(alpha: 0.9);

  /// Disabled content: 40 % (Deny while approving).
  static const double disabledOpacity = 0.4;

  /// Snapshot of a vanished/expired request (§9 B06): 60 %.
  static const double snapshotOpacity = 0.6;

  /// The arming sweep's label on the track: white 70 %.
  Color get armingLabel => colors.onApprove.withValues(alpha: 0.7);

  /// The masked well's dashed border width.
  static const double maskedBorder = 1.5;

  /// Focus ring width.
  static const double focusRing = 2;

  @override
  Ds copyWith() => this;

  @override
  Ds lerp(covariant ThemeExtension<Ds>? other, double t) {
    if (other is! Ds) return this;
    return t < 0.5 ? this : other;
  }
}

Color _hex(int v) => Color(v);

// §3.1 — Dark.
const _dark = DsColors(
  ground: Color(0xFF000000),
  page: Color(0xFF1C1C1E),
  control: Color(0xFF2C2C2E),
  controlPressed: Color(0xFF3A3A3C),
  field: Color(0xFF1C1C1E),
  well: Color(0xFF000000),
  wellEdge: Color(0xFF2C2C2E),
  separator: Color(0xFF38383A),
  label: Color(0xFFFFFFFF),
  label2: Color(0xFF98989F),
  label3: Color(0xFF6E6E73),
  tint: Color(0xFF3D9DFF),
  approve: Color(0xFF0A68F0),
  approvePressed: Color(0xFF0858CC),
  approveTrack: Color(0xFF182D4C),
  onApprove: Color(0xFFFFFFFF),
  success: Color(0xFF30D158),
  caution: Color(0xFFFF9F0A),
  danger: Color(0xFFFF6961),
  cautionWash: Color(0xFF3C2E1B),
  dangerWash: Color(0xFF3C2727),
  successWash: Color(0xFF1F3526),
  selectWash: Color(0xFF212E3E),
  timerFill: Color(0xFF2C2C2E),
  timerEdge: Color(0x00000000),
  switchOn: Color(0xFF30D158),
  switchThumb: Color(0xFFFFFFFF),
  badge: Color(0xFFFF453A),
  onBadge: Color(0xFFFFFFFF),
  scrim: Color(0x7A000000), // 48 %
  camera: Color(0xFF050505),
  cameraRing: Color(0xFF3A3A3C),
  homeIndicator: Color(0xFFFFFFFF),
);

// §3.1 — Dark, Increase Contrast.
const _darkIc = DsColors(
  ground: Color(0xFF000000),
  page: Color(0xFF1C1C1E),
  control: Color(0xFF3A3A3C),
  controlPressed: Color(0xFF48484A),
  field: Color(0xFF1C1C1E),
  well: Color(0xFF000000),
  wellEdge: Color(0xFF636366),
  separator: Color(0xFF545458),
  label: Color(0xFFFFFFFF),
  label2: Color(0xFFAEAEB2),
  label3: Color(0xFF8E8E93),
  tint: Color(0xFF5CB8FF),
  approve: Color(0xFF0050D0),
  approvePressed: Color(0xFF0040B0),
  approveTrack: Color(0xFF182D4C),
  onApprove: Color(0xFFFFFFFF),
  success: Color(0xFF4AD968),
  caution: Color(0xFFFFB340),
  danger: Color(0xFFFF8A84),
  cautionWash: Color(0xFF3C2E1B),
  dangerWash: Color(0xFF3C2727),
  successWash: Color(0xFF1F3526),
  selectWash: Color(0xFF212E3E),
  timerFill: Color(0xFF2C2C2E),
  timerEdge: Color(0x00000000),
  switchOn: Color(0xFF30D158),
  switchThumb: Color(0xFFFFFFFF),
  badge: Color(0xFFFF453A),
  onBadge: Color(0xFFFFFFFF),
  scrim: Color(0x99000000), // 60 %
  camera: Color(0xFF050505),
  cameraRing: Color(0xFF3A3A3C),
  homeIndicator: Color(0xFFFFFFFF),
);

// §3.1 — Light.
const _light = DsColors(
  ground: Color(0xFFF2F2F7),
  page: Color(0xFFFFFFFF),
  control: Color(0xFFE5E5EA),
  controlPressed: Color(0xFFD1D1D6),
  field: Color(0xFFFFFFFF),
  well: Color(0xFFF2F2F7),
  wellEdge: Color(0xFFD1D1D6),
  separator: Color(0xFFC6C6C8),
  label: Color(0xFF000000),
  label2: Color(0xFF636366),
  label3: Color(0xFF8E8E93),
  tint: Color(0xFF0066CC),
  approve: Color(0xFF0A68F0),
  approvePressed: Color(0xFF0858CC),
  approveTrack: Color(0xFFC9DEFC),
  onApprove: Color(0xFFFFFFFF),
  success: Color(0xFF007A2E),
  caution: Color(0xFFB25000),
  danger: Color(0xFFD70015),
  cautionWash: Color(0xFFF9F1EB),
  dangerWash: Color(0xFFFCEDEF),
  successWash: Color(0xFFEBF4EE),
  selectWash: Color(0xFFE6F0FA),
  timerFill: Color(0xFFFFFFFF),
  timerEdge: Color(0xFFD1D1D6),
  switchOn: Color(0xFF34C759),
  switchThumb: Color(0xFFFFFFFF),
  badge: Color(0xFFFF3B30),
  onBadge: Color(0xFFFFFFFF),
  scrim: Color(0x3D000000), // 24 %
  camera: Color(0xFF050505),
  cameraRing: Color(0xFF3A3A3C),
  homeIndicator: Color(0xFF000000),
);

// §3.1 — Light, Increase Contrast.
const _lightIc = DsColors(
  ground: Color(0xFFF2F2F7),
  page: Color(0xFFFFFFFF),
  control: Color(0xFFD1D1D6),
  controlPressed: Color(0xFFC7C7CC),
  field: Color(0xFFFFFFFF),
  well: Color(0xFFF2F2F7),
  wellEdge: Color(0xFF8E8E93),
  separator: Color(0xFF8E8E93),
  label: Color(0xFF000000),
  label2: Color(0xFF3A3A3C),
  label3: Color(0xFF6C6C70),
  tint: Color(0xFF0040DD),
  approve: Color(0xFF0050D0),
  approvePressed: Color(0xFF0040B0),
  approveTrack: Color(0xFFC9DEFC),
  onApprove: Color(0xFFFFFFFF),
  success: Color(0xFF00661F),
  caution: Color(0xFF8F3E00),
  danger: Color(0xFFB0000F),
  cautionWash: Color(0xFFF9F1EB),
  dangerWash: Color(0xFFFCEDEF),
  successWash: Color(0xFFEBF4EE),
  selectWash: Color(0xFFE6F0FA),
  timerFill: Color(0xFFFFFFFF),
  timerEdge: Color(0xFFD1D1D6),
  switchOn: Color(0xFF34C759),
  switchThumb: Color(0xFFFFFFFF),
  badge: Color(0xFFFF3B30),
  onBadge: Color(0xFFFFFFFF),
  scrim: Color(0x4D000000), // 30 %
  camera: Color(0xFF050505),
  cameraRing: Color(0xFF3A3A3C),
  homeIndicator: Color(0xFF000000),
);

// §3.3 — glass.
const _darkGlass = DsGlass(
  fill: Color(0x943A3A3C), // rgba(58,58,60,0.58)
  edge: Color(0x1FFFFFFF), // 12 %
  shadow: [BoxShadow(color: Color(0x73000000), blurRadius: 24, offset: Offset(0, 8))],
  highlight: Color(0x1AFFFFFF), // 10 %
  lozenge: Color(0x1FFFFFFF), // 12 %
  solidFill: Color(0xFF1C1C1E),
  solidEdge: Color(0xFF38383A),
);

const _lightGlass = DsGlass(
  fill: Color(0xB8FFFFFF), // 72 %
  edge: Color(0x0F000000), // 6 %
  shadow: [BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 8))],
  highlight: Color(0xD9FFFFFF), // 85 %
  lozenge: Color(0x0F000000), // 6 %
  solidFill: Color(0xFFFFFFFF),
  solidEdge: Color(0xFFC6C6C8),
);

/// For tests: all four colour sets.
@visibleForTesting
const Map<String, DsColors> dsColorSets = {
  'dark': _dark,
  'darkIc': _darkIc,
  'light': _light,
  'lightIc': _lightIc,
};
