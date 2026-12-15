/// The app's design tokens (plan STY-01): every visual decision — colour,
/// shape, type, chrome, elevation, density and component variant — in one
/// [ThemeExtension], resolved per [AppStyle] and [Brightness] by
/// [tokensFor]. Widgets read them with [AppTokens.of]; [appTheme] builds
/// the Material [ThemeData] (its [ColorScheme] included) from the same
/// tokens, so a style change reaches Material's own widgets too.
///
/// Nothing outside `lib/theme/` may hold a colour, radius or font-size
/// literal (test/theme/token_lint_test.dart).
library;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_style.dart';
import 'console.dart';
import 'daylight.dart';
import 'night_glass.dart';

export 'app_style.dart';

/// The tokens of [style] in [brightness] (and under Increase Contrast,
/// [highContrast]). Resolved once per combination and cached.
AppTokens tokensFor(
  AppStyle style,
  Brightness brightness, {
  bool highContrast = false,
}) =>
    _cache.putIfAbsent(
      (style, brightness, highContrast),
      () => switch (style) {
        AppStyle.nightGlass =>
          nightGlassTokens(brightness, highContrast: highContrast),
        AppStyle.console =>
          consoleTokens(brightness, highContrast: highContrast),
        AppStyle.daylight =>
          daylightTokens(brightness, highContrast: highContrast),
      },
    );

final Map<(AppStyle, Brightness, bool), AppTokens> _cache = {};

/// The design tokens of one style in one brightness.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.style,
    required this.brightness,
    required this.colorScheme,
    required this.palette,
    required this.shapes,
    required this.text,
    required this.chrome,
    required this.elevation,
    required this.density,
    required this.components,
  });

  final AppStyle style;
  final Brightness brightness;

  /// Material's roles, built from [palette] (seed tones, accent, text,
  /// surfaces, danger). [appTheme] uses it as the theme's colour scheme.
  final ColorScheme colorScheme;
  final AppPalette palette;
  final AppShapes shapes;
  final AppTypography text;
  final AppChrome chrome;
  final AppElevation elevation;
  final AppDensity density;
  final AppComponents components;

  /// The tokens in effect at [context]: the theme's, or — for a widget
  /// pumped without the app's theme (tests, a bare dialog) — Night Glass
  /// in the ambient brightness.
  static AppTokens of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppTokens>() ??
        tokensFor(AppStyle.nightGlass, theme.brightness);
  }

  @override
  AppTokens copyWith({
    AppStyle? style,
    Brightness? brightness,
    ColorScheme? colorScheme,
    AppPalette? palette,
    AppShapes? shapes,
    AppTypography? text,
    AppChrome? chrome,
    AppElevation? elevation,
    AppDensity? density,
    AppComponents? components,
  }) =>
      AppTokens(
        style: style ?? this.style,
        brightness: brightness ?? this.brightness,
        colorScheme: colorScheme ?? this.colorScheme,
        palette: palette ?? this.palette,
        shapes: shapes ?? this.shapes,
        text: text ?? this.text,
        chrome: chrome ?? this.chrome,
        elevation: elevation ?? this.elevation,
        density: density ?? this.density,
        components: components ?? this.components,
      );

  /// Tokens switch at the midpoint of a theme animation, like the theme's
  /// brightness does: the brightness-dependent values were constants picked
  /// by brightness before tokens existed, so this keeps every frame as it
  /// was.
  @override
  AppTokens lerp(covariant ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    return t < 0.5 ? this : other;
  }
}

/// One static radial glow of the scene background.
@immutable
class SceneGlow {
  const SceneGlow({
    required this.color,
    required this.opacity,
    required this.center,
    required this.reach,
  });

  final Color color;

  /// Opacity at the centre; it fades to 0 at the edge.
  final double opacity;

  /// Centre as fractions of the window's width and height.
  final Offset center;

  /// Radius as a share of the window's short side.
  final double reach;
}

/// Colours. Text and neutral surfaces live in [AppTokens.colorScheme]
/// (built from [seed], [textPrimary], [textSecondary], [surface] …); the
/// rest are the app's own roles.
@immutable
class AppPalette {
  const AppPalette({
    required this.seed,
    this.schemeVariant = DynamicSchemeVariant.tonalSpot,
    this.surfaceContainer,
    required this.accent,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.mutedLabelAlpha,
    required this.mutedLabelAlphaHighContrast,
    required this.surface,
    required this.surfaceRaised,
    required this.outline,
    required this.outlineVariant,
    required this.danger,
    required this.onDanger,
    required this.sceneBase,
    required this.sceneGlows,
    required this.sceneGrain,
    required this.card,
    required this.cardOpaque,
    required this.hairline,
    required this.hairlineHighContrast,
    required this.raisedHairline,
    required this.panelHairline,
    required this.segmentTrack,
    required this.segmentThumb,
    required this.pillSelected,
    this.selectedFrame,
    required this.paneTint,
    required this.seamLine,
    required this.success,
    required this.successText,
    required this.warning,
    required this.approvedMark,
    required this.onDangerFill,
    required this.trustFrameAlpha,
    required this.unknownTrustAlpha,
    required this.statusTintAlpha,
    required this.noticeTintAlpha,
    required this.iconTileTintAlpha,
    required this.pinOk,
    required this.pinWarning,
    required this.pinDanger,
    required this.pinInfo,
    required this.pinOkText,
    required this.pinWarningText,
    required this.pinInfoText,
    required this.pinEmptyBorder,
    required this.pinEmptyText,
    required this.panelBarrier,
    required this.lockVeil,
    required this.lockVeilAlpha,
    this.lockBlurSigma = 44,
    this.subtleFillAlpha = 0.5,
    this.dividerAlpha = 0.5,
    this.dangerOutlineAlpha = 128 / 255,
    this.dangerFrameAlpha = 0.6,
    this.cellOutlineAlpha = 0.55,
    this.bannerOutlineAlpha = 0.45,
    this.chipOutlineAlpha = 0.5,
    this.pillOutlineAlpha = 0.6,
    this.scrimAlpha = 0.88,
    this.handleAlpha = 64 / 255,
    this.faintTextAlpha = 0.6,
    this.disabledAlpha = 0.38,
    this.ringTrackAlpha = 0.45,
    this.selectedFrameAlpha = 0.55,
    this.fieldFill,
    this.inverseCard,
    this.resultFrameAlpha = 0.35,
    required this.skeleton,
    required this.snackBar,
    required this.onSnackBar,
    required this.demoRibbon,
    required this.brandTints,
  });

  /// This palette as a PIN result's inverse card in the other brightness
  /// ([AppComponents.inverseResult]): [inverseCard] as the card's surface
  /// when the style sets one.
  AppPalette asInverse() {
    final surface = inverseCard;
    if (surface == null) return this;
    return _withCard(surface);
  }

  AppPalette _withCard(Color surface) {
    final card = surface;
    final cardOpaque = surface;
    return AppPalette(
      seed: seed,
      schemeVariant: schemeVariant,
      surfaceContainer: surfaceContainer,
      accent: accent,
      onAccent: onAccent,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      mutedLabelAlpha: mutedLabelAlpha,
      mutedLabelAlphaHighContrast: mutedLabelAlphaHighContrast,
      surface: surface,
      surfaceRaised: surfaceRaised,
      outline: outline,
      outlineVariant: outlineVariant,
      danger: danger,
      onDanger: onDanger,
      sceneBase: sceneBase,
      sceneGlows: sceneGlows,
      sceneGrain: sceneGrain,
      card: card,
      cardOpaque: cardOpaque,
      hairline: hairline,
      hairlineHighContrast: hairlineHighContrast,
      raisedHairline: raisedHairline,
      panelHairline: panelHairline,
      segmentTrack: segmentTrack,
      segmentThumb: segmentThumb,
      pillSelected: pillSelected,
      selectedFrame: selectedFrame,
      paneTint: paneTint,
      seamLine: seamLine,
      success: success,
      successText: successText,
      warning: warning,
      approvedMark: approvedMark,
      onDangerFill: onDangerFill,
      trustFrameAlpha: trustFrameAlpha,
      unknownTrustAlpha: unknownTrustAlpha,
      statusTintAlpha: statusTintAlpha,
      noticeTintAlpha: noticeTintAlpha,
      iconTileTintAlpha: iconTileTintAlpha,
      pinOk: pinOk,
      pinWarning: pinWarning,
      pinDanger: pinDanger,
      pinInfo: pinInfo,
      pinOkText: pinOkText,
      pinWarningText: pinWarningText,
      pinInfoText: pinInfoText,
      pinEmptyBorder: pinEmptyBorder,
      pinEmptyText: pinEmptyText,
      panelBarrier: panelBarrier,
      lockVeil: lockVeil,
      lockVeilAlpha: lockVeilAlpha,
      lockBlurSigma: lockBlurSigma,
      subtleFillAlpha: subtleFillAlpha,
      dividerAlpha: dividerAlpha,
      dangerOutlineAlpha: dangerOutlineAlpha,
      dangerFrameAlpha: dangerFrameAlpha,
      cellOutlineAlpha: cellOutlineAlpha,
      bannerOutlineAlpha: bannerOutlineAlpha,
      chipOutlineAlpha: chipOutlineAlpha,
      pillOutlineAlpha: pillOutlineAlpha,
      scrimAlpha: scrimAlpha,
      handleAlpha: handleAlpha,
      faintTextAlpha: faintTextAlpha,
      disabledAlpha: disabledAlpha,
      ringTrackAlpha: ringTrackAlpha,
      selectedFrameAlpha: selectedFrameAlpha,
      fieldFill: fieldFill,
      inverseCard: inverseCard,
      resultFrameAlpha: resultFrameAlpha,
      skeleton: skeleton,
      snackBar: snackBar,
      onSnackBar: onSnackBar,
      demoRibbon: demoRibbon,
      brandTints: brandTints,
    );
  }

  // ── Material roles (→ colorScheme) ──────────────────────────────────────

  /// The tonal seed Material derives the neutral tones from, and how
  /// (Console: monochrome).
  final Color seed;
  final DynamicSchemeVariant schemeVariant;

  /// Material's containers (dialogs, menus, sheets) when the style sets
  /// them; null = the seed's tones (Night Glass).
  final Color? surfaceContainer;

  /// The accent (active tab underline, the Approve fill) and its label.
  final Color accent;
  final Color onAccent;

  /// Text: primary (onSurface) and secondary (onSurfaceVariant). Faint text
  /// (inactive tab labels) is [textPrimary] at [mutedLabelAlpha]
  /// ([mutedLabelAlphaHighContrast] under Increase Contrast).
  final Color textPrimary;
  final Color textSecondary;
  final double mutedLabelAlpha;
  final double mutedLabelAlphaHighContrast;

  /// Material's surface and its highest container (phrase chips, fields).
  final Color surface;
  final Color surfaceRaised;
  final Color outline;
  final Color outlineVariant;

  /// Errors, Deny, the denied-IP frame.
  final Color danger;
  final Color onDanger;

  // ── Scene ──────────────────────────────────────────────────────────────

  /// The background under every screen (and the PIN privacy cover).
  final Color sceneBase;
  final List<SceneGlow> sceneGlows;

  /// The overlay-blended noise grain's paint colour; null = no grain.
  final Color? sceneGrain;

  // ── Content surfaces ───────────────────────────────────────────────────

  /// [ContentCard]'s ~98 % surface.
  final Color card;

  /// The same surface fully opaque: menus, the PIN result strip.
  final Color cardOpaque;

  /// The card's hairline, and its Increase Contrast edge.
  final Color hairline;
  final Color hairlineHighContrast;

  /// The PIN result strip's hairline.
  final Color raisedHairline;

  /// The Settings side panel's hairline.
  final Color panelHairline;

  /// [SegmentedTabs]' track and selected segment.
  final Color segmentTrack;
  final Color segmentThumb;

  /// A selected option pill (they sit on cards, where a white thumb would
  /// vanish in the light theme).
  final Color pillSelected;

  /// The frame of the selected request in a two-pane list; null = the
  /// text colour at 55 % (Night Glass).
  final Color? selectedFrame;

  /// Two-pane layouts (iPhone Duo unfolded, landscape): a fill behind the
  /// Verify pane, and a line along the seam between the panes. Null = none
  /// (Night Glass: the scene runs under both panes, the fold is the seam).
  final Color? paneTint;
  final Color? seamLine;

  // ── Status ─────────────────────────────────────────────────────────────

  /// Known IP, a valid client certificate (frames, icons) …
  final Color success;

  /// … and as text: ≥ 4.5:1 on the card and on the scene.
  final Color successText;

  /// A certificate that expires soon.
  final Color warning;

  /// The history's "approved" mark.
  final Color approvedMark;

  /// An icon on a [danger] fill (the history's swipe-to-delete).
  final Color onDangerFill;

  /// The trust frame's opacity (known / denied IP), and the unknown one's.
  final double trustFrameAlpha;
  final double unknownTrustAlpha;

  /// Tints: a status fill (word and walk cells, warning chip), a notice's
  /// background, an icon tile (device icons, digit cells).
  final double statusTintAlpha;
  final double noticeTintAlpha;
  final double iconTileTintAlpha;

  /// The PIN tools' cell colours (borders, fills, icons) …
  final Color pinOk;
  final Color pinWarning;
  final Color pinDanger;
  final Color pinInfo;

  /// … and their text variants (≥ 4.5:1 on the card and on their tint).
  final Color pinOkText;
  final Color pinWarningText;
  final Color pinInfoText;

  /// An empty word cell's border and an empty cell's text.
  final Color pinEmptyBorder;
  final Color pinEmptyText;

  // ── Scrims and overlays ────────────────────────────────────────────────

  /// The barrier behind the Settings side panel.
  final Color panelBarrier;

  /// The lock veil's colour and its opacity when fully locked.
  final Color lockVeil;
  final double lockVeilAlpha;

  /// The lock veil's blur (its sigma) when fully locked.
  final double lockBlurSigma;

  // ── Opacities of derived colours ───────────────────────────────────────
  // A role colour at one of these opacities: the same in every style
  // unless a style sets its own.

  /// A soft fill: the raised surface behind a code box or a vector cell.
  final double subtleFillAlpha;

  /// Table rules and dividers (outlineVariant).
  final double dividerAlpha;

  /// The outline of a destructive outlined button (Log out, Wipe all).
  final double dangerOutlineAlpha;

  /// The frame of a card that reports an error (a session that ended).
  final double dangerFrameAlpha;

  /// A coloured cell's outline (the PIN tools' digit and word cells).
  final double cellOutlineAlpha;

  /// A warning banner's outline, and a warning chip's.
  final double bannerOutlineAlpha;
  final double chipOutlineAlpha;

  /// An unselected option pill's outline.
  final double pillOutlineAlpha;

  /// The surface over a result while a message covers it (Copied).
  final double scrimAlpha;

  /// The bottom sheet's drag handle.
  final double handleAlpha;

  /// Text that only labels the build (the version line).
  final double faintTextAlpha;

  /// A disabled control's label and icon (Material's 38 %).
  final double disabledAlpha;

  /// The countdown ring's track.
  final double ringTrackAlpha;

  /// A filled text field's box ([AppComponents.filledFields]); null = the
  /// raised surface.
  final Color? fieldFill;

  /// The accent's opacity in a result card's frame
  /// ([AppComponents.resultAccentFrame]).
  final double resultFrameAlpha;

  /// The card's surface when this palette serves as a PIN result's inverse
  /// card ([asInverse]); null = [card].
  final Color? inverseCard;

  /// The selected request's frame where the style sets no
  /// [selectedFrame]: the text colour at this opacity.
  final double selectedFrameAlpha;

  /// The lock skeleton's silhouettes.
  final Color skeleton;

  /// SnackBars (the same in both brightnesses).
  final Color snackBar;
  final Color onSnackBar;

  /// The DEMO ribbon.
  final Color demoRibbon;

  /// Browser brand colours that tint a device's icon tile; empty = neutral
  /// tiles.
  final Map<String, Color> brandTints;
}

/// Corner radii and the corner geometry.
@immutable
class AppShapes {
  const AppShapes({
    required this.corner,
    required this.card,
    required this.strip,
    required this.rail,
    required this.menu,
    required this.pill,
    required this.overlay,
    required this.control,
    required this.snackBar,
    required this.banner,
    required this.segmented,
    required this.cell,
    required this.cellSmall,
    required this.chip,
    required this.indicator,
    required this.iconTileRatio,
    required this.brandMarkRatio,
    required this.tile,
    required this.buttonRect,
  });

  final CornerShape corner;

  /// [ContentCard].
  final double card;

  /// The PIN result strip.
  final double strip;

  /// The side rail's panel.
  final double rail;

  /// Popup menus (the setup screen's language menu).
  final double menu;

  /// Small glass pills (the keyboard's Done).
  final double pill;

  /// Glass overlays: the Settings panel, [ChromeSurface]'s default.
  final double overlay;

  /// Controls inside content: fields, notices, the IP frame, phrase tiles,
  /// the request card's buttons.
  final double control;
  final double snackBar;

  /// The PIN banner and the copy overlay.
  final double banner;

  /// [SegmentedTabs]' track (the thumb is concentric).
  final double segmented;

  /// Digit cells and the PIN tools' value boxes; word and walk cells.
  final double cell;
  final double cellSmall;

  /// The request card's phrase chips.
  final double chip;

  /// Small bars: the digit-group dash, the sheet handle.
  final double indicator;

  /// A device icon tile's radius as a share of its side.
  final double iconTileRatio;

  /// The brand mark's radius as a share of its side (iOS app icon).
  final double brandMarkRatio;

  /// The Verify pane's phrase tiles and the list pane's request rows.
  final double tile;

  /// A [ButtonShape.rect] button's corner radius.
  final double buttonRect;

  /// The border of a Material button in this style's [ButtonShape]
  /// ([AppComponents.buttons]): null = Material's own stadium (pill).
  OutlinedBorder? buttonBorder(ButtonShape shape) => switch (shape) {
        ButtonShape.pill => null,
        ButtonShape.rect => rounded(buttonRect),
      };

  /// A capsule in this style's [ButtonShape]: a stadium for pills, the
  /// button corner for rect (option pills, chips).
  OutlinedBorder capsule(ButtonShape shape,
          {BorderSide side = BorderSide.none}) =>
      switch (shape) {
        ButtonShape.pill => StadiumBorder(side: side),
        ButtonShape.rect => rounded(buttonRect, side: side),
      };

  /// A rounded border of [radius] in this style's corner geometry.
  OutlinedBorder rounded(double radius, {BorderSide side = BorderSide.none}) =>
      switch (corner) {
        CornerShape.superellipse => RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(radius), side: side),
        CornerShape.rect => RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius), side: side),
      };

  /// A glass shape of [radius] in this style's corner geometry.
  LiquidShape glass(double radius) => switch (corner) {
        CornerShape.superellipse =>
          LiquidRoundedSuperellipse(borderRadius: radius),
        CornerShape.rect => LiquidRoundedRectangle(borderRadius: radius),
      };
}

/// Type: families, the scale, weights and tracking.
@immutable
class AppTypography {
  const AppTypography({
    required this.uiFamily,
    required this.mono,
    required this.monoFallback,
    required this.largeTitle,
    required this.display,
    required this.title1,
    required this.heroDigit,
    required this.code,
    required this.title2,
    required this.title3,
    required this.emphasis,
    required this.headline,
    required this.callout,
    required this.subhead,
    required this.body,
    required this.footnote,
    required this.caption1,
    required this.caption2,
    required this.micro,
    required this.medium,
    required this.semibold,
    required this.bold,
    required this.titleTracking,
    required this.codeTracking,
    required this.digitTracking,
    required this.digitTrackingWide,
    required this.labelStyle,
    required this.labelTracking,
    required this.phraseTile,
    required this.eyebrowTracking,
    required this.barTitle,
    required this.barTitleWeight,
    this.barTitleMono = false,
    this.materialDelta = 0,
    this.eyebrowCaps = true,
  });

  /// The UI family; null = the platform's (SF Pro / Roboto).
  final String? uiFamily;

  /// The monospaced family, and the fallbacks the PIN tools add to it.
  final String mono;
  final List<String> monoFallback;

  // The scale, in logical points at text scale 1.0 (see TypeScale).
  final double largeTitle; // 34
  final double display; // 30: PIN Shift's output digits
  final double title1; // 28: the top bar's title, big digit cells
  final double heroDigit; // 26: the legacy mask's output
  final double code; // 24: one-time codes, the roomy Verify phrase
  final double title2; // 22: Verify's device, phrase tiles, strip digits
  final double title3; // 20: a revealed PIN, vector cells
  final double emphasis; // 18: PIN outputs and inputs in mono
  final double headline; // 17
  final double callout; // 16: mono fields, walk characters
  final double subhead; // 15: top-bar tab labels
  final double body; // 14: Material's body/label size
  final double footnote; // 13: phrase chips, word cells
  final double caption1; // 12
  final double caption2; // 11: the floor for text that stands alone
  final double micro; // 9: a word cell's index (the cell shows the word)

  final FontWeight medium;
  final FontWeight semibold;
  final FontWeight bold;

  /// Tracking of the top bar's title, one-time codes and PIN outputs.
  final double titleTracking;
  final double codeTracking;
  final double digitTracking;
  final double digitTrackingWide;

  /// How small labels are set, and their tracking.
  final LabelStyle labelStyle;
  final double labelTracking;

  /// The Verify pane's phrase words (the roomy, two-per-row tiles).
  final double phraseTile;

  /// Tracking of an eyebrow: a small label set in capitals above the
  /// content it names (the Verify pane's "FINGERPRINT PHRASE").
  final double eyebrowTracking;

  /// The top bar's title: its size and weight, and whether it is set like
  /// a label in monospaced capitals (with [labelTracking]).
  final double barTitle;
  final FontWeight barTitleWeight;
  final bool barTitleMono;

  /// Points added to every size of Material's text theme (body, labels,
  /// titles); 0 = Material's own scale.
  final double materialDelta;

  /// Whether [mono] is the bundled variable font (JetBrains Mono): its
  /// weights live on the 'wght' axis, which a [FontWeight] alone does not
  /// move — see [weighted].
  bool get monoIsVariable => mono == kAppMonoFamily;

  /// The 'wght' axis for [weight] when [mono] is variable; null otherwise
  /// (a static face picks its weight from [TextStyle.fontWeight]). For a
  /// span that changes only the weight of a mono parent.
  List<FontVariation>? monoAxes(FontWeight weight) =>
      monoIsVariable ? [FontVariation('wght', weight.value.toDouble())] : null;

  /// [style] with its weight on the variable mono's 'wght' axis too, when it
  /// is set in that family (regular when it names no weight), so w500 and
  /// w600 render as their true weights. Call it last: a later
  /// `copyWith(fontWeight:)` leaves the axis behind.
  TextStyle weighted(TextStyle style) =>
      style.fontFamily == mono && monoIsVariable
          ? style.copyWith(
              fontVariations: monoAxes(style.fontWeight ?? FontWeight.w400))
          : style;

  /// What a screen reader says for [original] shown as [shown] (a label
  /// in capitals, an eyebrow): the words as written — capitals can be
  /// spelled out letter by letter — or null when they are the same.
  static String? spoken(String original, String shown) =>
      shown == original ? null : original;

  /// The top bar's [title] as this style sets it.
  String barTitleText(String title) =>
      barTitleMono ? title.toUpperCase() : title;

  /// The top bar's title style from [base]; [tight] drops a mono title's
  /// tracking (large text, where every point of width counts).
  TextStyle? barTitleStyle(TextStyle? base, {bool tight = false}) =>
      barTitleMono
          ? weighted((base ?? const TextStyle()).copyWith(
              fontFamily: mono,
              fontFamilyFallback: monoFallback,
              fontSize: barTitle,
              fontWeight: barTitleWeight,
              letterSpacing: tight ? base?.letterSpacing : labelTracking,
            ))
          : base?.copyWith(
              fontSize: barTitle,
              fontWeight: barTitleWeight,
              letterSpacing: titleTracking,
            );

  /// [text] as a small label in this style's [labelStyle]: as written
  /// ([LabelStyle.sentence]) or in capitals ([LabelStyle.monoCaps]).
  /// (A capital label drops a trailing colon, like an eyebrow.)
  String labelText(String text) => labelStyle == LabelStyle.monoCaps
      ? text.replaceAll(RegExp(r'[:：]\s*$'), '').toUpperCase()
      : text;

  /// [base] for a small label in this style's [labelStyle]: unchanged
  /// ([LabelStyle.sentence]), or monospaced with [labelTracking].
  TextStyle? label(TextStyle? base) => switch (labelStyle) {
        LabelStyle.sentence => base,
        LabelStyle.monoCaps => weighted((base ?? const TextStyle()).copyWith(
            fontFamily: mono,
            fontFamilyFallback: monoFallback,
            letterSpacing: labelTracking,
          )),
      };

  /// An eyebrow (see [eyebrowTracking]): [text] in capitals, without a
  /// trailing colon. Monospaced under [LabelStyle.monoCaps].
  String eyebrowText(String text) {
    final bare = text.replaceAll(RegExp(r'[:：]\s*$'), '');
    return eyebrowCaps ? bare.toUpperCase() : bare;
  }

  /// Whether an eyebrow is set in capitals; false = as written (Daylight's
  /// softer captions).
  final bool eyebrowCaps;

  TextStyle? eyebrow(TextStyle? base) => switch (labelStyle) {
        LabelStyle.sentence =>
          base?.copyWith(letterSpacing: eyebrowTracking, fontWeight: semibold),
        LabelStyle.monoCaps => label(base),
      };

  /// The PIN tools' monospaced style (words, digits, passwords).
  TextStyle monoStyle({
    required double size,
    FontWeight? weight,
    Color? color,
    double? letterSpacing,
  }) =>
      weighted(TextStyle(
        fontFamily: mono,
        fontFamilyFallback: monoFallback,
        fontSize: size,
        fontWeight: weight ?? semibold,
        color: color,
        letterSpacing: letterSpacing,
      ));
}

/// Navigation and overlay chrome: glass or flat.
@immutable
class AppChrome {
  const AppChrome({
    required this.glass,
    required this.barGlass,
    required this.overlayGlass,
    required this.barQuality,
    required this.pillQuality,
    required this.overlayBackingAlpha,
    required this.edgeAlpha,
    this.flatEdge,
    this.flatShadows = const [],
    LiquidGlassSettings? railGlass,
  }) : railGlass = railGlass ?? barGlass;

  /// Whether navigation and overlays are glass; false = always drawn as
  /// their opaque stand-in (as under Reduce Transparency).
  final bool glass;

  /// The edge-to-edge top bar (no refraction rim).
  final LiquidGlassSettings barGlass;

  /// The side rail (the bar's glass unless the style sets its own).
  final LiquidGlassSettings railGlass;

  /// Overlays: the Settings sheet and panel, the keyboard's Done pill.
  final LiquidGlassSettings overlayGlass;

  final GlassQuality barQuality;
  final GlassQuality pillQuality;

  /// The Settings panel's content backing: the glass tint at this opacity.
  final double overlayBackingAlpha;

  /// The Increase Contrast edge where chrome meets content: onSurface at
  /// this opacity.
  final double edgeAlpha;

  /// Flat chrome ([glass] off): the hairline along its content edge (the
  /// bar's bottom, a rounded surface's outline), and the shadows that lift
  /// a rounded surface (the rail, the Settings panel). Null / empty = none.
  final Color? flatEdge;
  final List<BoxShadow> flatShadows;
}

/// Shadows.
@immutable
class AppElevation {
  const AppElevation({
    required this.card,
    required this.strip,
    required this.brandMark,
    required this.snackBar,
  });

  /// [ContentCard]'s lift off the scene.
  final List<BoxShadow> card;

  /// The PIN result strip's (content scrolls under it).
  final List<BoxShadow> strip;

  /// The brand mark's shadow colour; see [brandMarkShadows].
  final Color brandMark;

  /// The brand mark's shadow at [size]: its blur and offset follow it.
  List<BoxShadow> brandMarkShadows(double size) => [
        BoxShadow(
          color: brandMark,
          blurRadius: size / 4,
          offset: Offset(0, size / 18),
        ),
      ];

  /// SnackBar elevation.
  final double snackBar;
}

/// Paddings and gaps of cards and lists.
@immutable
class AppDensity {
  const AppDensity({
    required this.cardPadding,
    required this.listCardMargin,
    required this.historyCardPadding,
    required this.stripPadding,
    required this.noticePadding,
    required this.phraseTilePadding,
    required this.phraseTilePaddingDense,
    required this.phraseTileGap,
    required this.phraseChipPadding,
    required this.phraseChipGap,
    required this.snackBarInset,
    required this.paneTilePadding,
    required this.paneTilePaddingDense,
    required this.rowPadding,
    required this.paneButtonHeight,
  });

  final EdgeInsets cardPadding;
  final EdgeInsets listCardMargin;
  final EdgeInsets historyCardPadding;
  final EdgeInsetsDirectional stripPadding;
  final EdgeInsets noticePadding;
  final EdgeInsets phraseTilePadding;
  final EdgeInsets phraseTilePaddingDense;
  final double phraseTileGap;
  final EdgeInsets phraseChipPadding;
  final double phraseChipGap;
  final EdgeInsets snackBarInset;

  /// The numbered phrase tiles of a Verify pane drawn on the pane itself
  /// ([AppPalette.paneTint]), and their denser stacked-layout variant.
  final EdgeInsets paneTilePadding;
  final EdgeInsets paneTilePaddingDense;

  /// A request row in the list pane.
  final EdgeInsets rowPadding;

  /// Deny and Approve at the foot of a Verify pane drawn on the pane.
  final double paneButtonHeight;
}

/// Component variants a style picks.
@immutable
class AppComponents {
  const AppComponents({
    required this.phrase,
    required this.requestList,
    required this.buttons,
    required this.segmented,
    this.inverseResult = false,
    this.stackDecision = false,
    this.filledFields = false,
    this.capsuleChips = true,
    this.digitLine = false,
    this.askCopy = false,
    this.railIndicator = RailIndicator.underline,
    this.resultAccentFrame = false,
    this.inkSwitches = false,
  });

  /// Whether switches are tinted in the ink (on every platform: Console's
  /// monochrome, mockup B); false = the platform's (iOS green) on Apple,
  /// the ink elsewhere.
  final bool inkSwitches;

  /// Whether a PIN tool's result card is framed in the accent in the dense
  /// (folded) layout (Night Glass, mockup A-folded-pin).
  final bool resultAccentFrame;

  /// How the side rail marks its active tab.
  final RailIndicator railIndicator;

  /// Whether the Verify pane talks to the user (Daylight, mockup C): "Is
  /// this you?" above the request, "Same words on your other screen?" over
  /// the phrase, and "Yes, approve" / "No, deny"; false = the plain labels.
  final bool askCopy;

  /// Whether a PIN is shown as ONE bordered line of digits in groups of
  /// four ("2468 0246", Console, mockup B); false = a cell per digit.
  final bool digitLine;

  /// Whether status chips (a PIN tool's warning) are capsules; false =
  /// rounded rectangles ([AppShapes.control]) whose icon sits by the first
  /// line, for chips that wrap (Daylight's larger text).
  final bool capsuleChips;

  /// Whether text fields are soft filled boxes without an outline until
  /// focused (Daylight); false = outlined fields.
  final bool filledFields;

  /// Whether Approve and Deny always stack full width, Approve on top
  /// (Daylight); false = side by side while they fit.
  final bool stackDecision;

  /// Whether a PIN tool's result sits on an inverse card (the other
  /// brightness of the style: dark on a light page, light on a dark one).
  final bool inverseResult;

  final PhraseLayout phrase;
  final RequestListLayout requestList;
  final ButtonShape buttons;
  final SegmentedStyle segmented;
}
