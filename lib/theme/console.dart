/// Console (plan STY-05, canvas direction B): a monochrome, flat,
/// information-dense look. Near-black (dark) or a "paper console" (light)
/// with graphite text; opaque chrome with hairline edges instead of glass;
/// barely rounded rectangles; small labels in monospaced capitals; the
/// request list as a table and the fingerprint phrase as a numbered column.
/// The one colour is the accent, kept to Approve and the active tab.
///
/// Every text pair here clears WCAG AA (test/theme/contrast_test.dart).
library;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_colors.dart';
import 'app_tokens.dart';

/// The bundled monospaced family (assets/fonts/JetBrainsMono, OFL): the
/// labels, figures, addresses and phrase of Console and Daylight. Night
/// Glass keeps the platform's monospace.
const String kAppMonoFamily = 'JetBrains Mono';

/// What the bundled mono falls back to: the platforms' own monospaced
/// faces (Arabic and CJK labels fall through to the system fonts).
const List<String> kAppMonoFallback = ['Menlo', 'Roboto Mono', 'monospace'];

/// Console in [brightness].
AppTokens consoleTokens(Brightness brightness, {bool highContrast = false}) {
  final dark = brightness == Brightness.dark;

  // Neutrals. Dark: near-black, surfaces a step up, hairlines two steps
  // up. Light: warm off-white paper with graphite ink.
  final scene = dark ? const Color(0xFF0C0C0D) : const Color(0xFFF4F3EF);
  final surface = dark ? const Color(0xFF111113) : const Color(0xFFFBFAF7);
  final raised = dark ? const Color(0xFF1C1C1F) : const Color(0xFFECEBE6);
  final container = dark ? const Color(0xFF17181B) : const Color(0xFFFBFAF7);
  final hairline = dark ? const Color(0xFF262628) : const Color(0xFFDDDBD5);
  final strongLine = dark ? const Color(0xFF3A3A3D) : const Color(0xFFC9C7C0);
  final ink = dark ? const Color(0xFFEDEDED) : const Color(0xFF1F1F21);
  // Secondary text: ≥ 4.5:1 on every surface, the raised one included.
  final inkSecondary = dark ? const Color(0xFF8E8E93) : const Color(0xFF5C5C60);

  // The accent: a system blue deepened until its white label reads at
  // ≥ 4.5:1 (#0A84FF would be 3.65:1); Increase Contrast takes Apple's
  // accessible variants (white 7.56:1 / black 7.42:1).
  final accent = highContrast
      ? accentFor(brightness, highContrast: true)
      : dark
          ? const Color(0xFF0A6CFF)
          : const Color(0xFF0062E6);
  final onAccent =
      highContrast ? onAccentFor(brightness, highContrast: true) : Colors.white;

  // Status, desaturated toward the monochrome; each ≥ 4.5:1 as text on
  // the surfaces and on its own 12 % tint.
  final success = dark ? const Color(0xFF62B883) : const Color(0xFF1E7543);
  final warning = dark ? const Color(0xFFD6A24A) : const Color(0xFF8F5A00);
  final danger = dark ? const Color(0xFFEC6A61) : const Color(0xFFB3261E);
  final info = dark ? const Color(0xFF7DA2E8) : const Color(0xFF2F55B8);

  final palette = AppPalette(
    seed: dark ? const Color(0xFF8E8E93) : const Color(0xFF5C5C60),
    schemeVariant: DynamicSchemeVariant.monochrome,
    surfaceContainer: container,
    accent: accent,
    onAccent: onAccent,
    textPrimary: ink,
    textSecondary: inkSecondary,
    // Faint (inactive tabs): ink at 60 % — ≥ 4.5:1 on the bar and rail.
    mutedLabelAlpha: dark ? 0.58 : 0.66,
    mutedLabelAlphaHighContrast: 0.85,
    surface: surface,
    surfaceRaised: raised,
    outline: strongLine,
    outlineVariant: hairline,
    danger: danger,
    onDanger: dark ? const Color(0xFF0C0C0D) : Colors.white,
    sceneBase: scene,
    sceneGlows: const [],
    sceneGrain: null,
    card: surface,
    cardOpaque: surface,
    hairline: hairline,
    hairlineHighContrast:
        dark ? const Color(0xFF8E8E93) : const Color(0xFF6A6A6E),
    raisedHairline: strongLine,
    panelHairline: hairline,
    segmentTrack: raised,
    segmentThumb: surface,
    pillSelected: raised,
    // Two panes: the Verify half is a surface of its own, a hairline at
    // the seam (mockup B).
    paneTint: surface,
    seamLine: hairline,
    success: success,
    successText: success,
    warning: warning,
    approvedMark: success,
    onDangerFill: dark ? const Color(0xFF0C0C0D) : Colors.white,
    trustFrameAlpha: 0.7,
    unknownTrustAlpha: 1,
    statusTintAlpha: 0.12,
    noticeTintAlpha: 0.08,
    iconTileTintAlpha: 0.10,
    pinOk: success,
    pinWarning: warning,
    pinDanger: danger,
    pinInfo: info,
    pinOkText: success,
    pinWarningText: warning,
    pinInfoText: info,
    pinEmptyBorder: strongLine,
    pinEmptyText: inkSecondary,
    panelBarrier: Colors.black.withValues(alpha: dark ? 0.5 : 0.18),
    lockVeil: scene,
    lockVeilAlpha: 0.6,
    skeleton: ink.withValues(alpha: 0.08),
    // Inverse, like a terminal's status line.
    snackBar: dark ? const Color(0xFFEDEDED) : const Color(0xFF1F1F21),
    onSnackBar: dark ? const Color(0xFF0C0C0D) : const Color(0xFFF4F3EF),
    demoRibbon: Colors.deepOrange,
    // Monochrome device icons.
    brandTints: const {},
  );

  // Flat chrome: the bar is the scene with a hairline under it; the rail
  // and overlays are opaque surfaces outlined by a hairline.
  LiquidGlassSettings flat(Color c) => LiquidGlassSettings(
        glassColor: c,
        blur: 0,
        thickness: 0,
        lightIntensity: 0,
        chromaticAberration: 0,
      );

  return AppTokens(
    style: AppStyle.console,
    brightness: brightness,
    colorScheme: colorSchemeFor(palette, brightness),
    palette: palette,
    shapes: const AppShapes(
      corner: CornerShape.rect,
      card: 6,
      strip: 6,
      rail: 6,
      menu: 6,
      pill: 6,
      overlay: 6,
      control: 6,
      snackBar: 4,
      banner: 6,
      segmented: 4,
      cell: 4,
      cellSmall: 3,
      chip: 4,
      indicator: 1,
      iconTileRatio: 0.2,
      brandMarkRatio: 0.2237,
      tile: 6,
      buttonRect: 6,
    ),
    text: const AppTypography(
      uiFamily: null,
      mono: kAppMonoFamily,
      monoFallback: kAppMonoFallback,
      largeTitle: 34,
      display: 30,
      title1: 28,
      heroDigit: 26,
      code: 24,
      title2: 20,
      title3: 20,
      emphasis: 18,
      headline: 17,
      callout: 16,
      subhead: 15,
      body: 14,
      footnote: 13,
      caption1: 12,
      caption2: 11,
      micro: 9,
      medium: FontWeight.w500,
      semibold: FontWeight.w600,
      bold: FontWeight.w700,
      titleTracking: -0.2,
      codeTracking: 6,
      digitTracking: 1,
      digitTrackingWide: 2,
      labelStyle: LabelStyle.monoCaps,
      labelTracking: 0.6,
      phraseTile: 24,
      eyebrowTracking: 0.6,
      barTitle: 17,
      barTitleWeight: FontWeight.w600,
      barTitleMono: true,
    ),
    chrome: AppChrome(
      glass: false,
      barGlass: flat(scene),
      railGlass: flat(scene),
      overlayGlass: flat(container),
      barQuality: GlassQuality.standard,
      pillQuality: GlassQuality.standard,
      overlayBackingAlpha: 1,
      edgeAlpha: 0.45,
      flatEdge: hairline,
    ),
    elevation: AppElevation(
      card: const [],
      strip: const [],
      brandMark: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
      snackBar: 0,
    ),
    density: const AppDensity(
      cardPadding: EdgeInsets.all(14),
      listCardMargin: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      historyCardPadding: EdgeInsets.all(10),
      stripPadding: EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
      noticePadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      phraseTilePadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      phraseTilePaddingDense: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      phraseTileGap: 6,
      phraseChipPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      phraseChipGap: 4,
      snackBarInset: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      paneTilePadding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      paneTilePaddingDense: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      rowPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      paneButtonHeight: 48,
    ),
    components: const AppComponents(
      phrase: PhraseLayout.list,
      requestList: RequestListLayout.table,
      buttons: ButtonShape.rect,
      segmented: SegmentedStyle.underline,
      digitLine: true,
      railIndicator: RailIndicator.cell,
      inkSwitches: true,
    ),
  );
}
