/// Night Glass (plan STY-01/02): the app's original iOS 26 Liquid Glass
/// look, as tokens. Every value here is the one the widgets used before the
/// token system existed — `test/layout/compact_invariance_test.dart` proves
/// the screens are pixel-identical.
library;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_colors.dart';
import 'app_tokens.dart';
import 'brand_colors.dart';
import 'type_scale.dart';

/// Night Glass in [brightness].
AppTokens nightGlassTokens(
  Brightness brightness, {
  bool highContrast = false,
}) {
  const style = AppStyle.nightGlass;
  final dark = brightness == Brightness.dark;
  const components = _variants;
  // Material's tonal scheme from the seed: the neutral roles below are its
  // tones, so the scheme rebuilt from the palette is the same scheme.
  final seeded =
      ColorScheme.fromSeed(seedColor: Colors.blue, brightness: brightness);
  final palette = AppPalette(
    seed: Colors.blue,
    accent: accentFor(brightness, highContrast: highContrast),
    onAccent: onAccentFor(brightness, highContrast: highContrast),
    textPrimary: seeded.onSurface,
    textSecondary: seeded.onSurfaceVariant,
    mutedLabelAlpha: 0.64,
    mutedLabelAlphaHighContrast: 0.85,
    surface: seeded.surface,
    surfaceRaised: seeded.surfaceContainerHighest,
    outline: seeded.outline,
    outlineVariant: seeded.outlineVariant,
    danger: seeded.error,
    onDanger: seeded.onError,
    // Near-black, not pure #000 — pure black kills the refraction on OLED.
    sceneBase: dark ? const Color(0xFF0A0A0F) : const Color(0xFFF5F5F7),
    // Static radial glows: dark ~10-12 % / ~8 %, light ~5-6 %.
    sceneGlows: [
      SceneGlow(
        color: const Color(0xFF1B1E4B),
        opacity: dark ? 0.11 : 0.06,
        center: const Offset(0.08, 0.06),
        reach: 0.70,
      ),
      SceneGlow(
        color: const Color(0xFF2A1B4B),
        opacity: dark ? 0.08 : 0.05,
        center: const Offset(0.92, 0.94),
        reach: 0.60,
      ),
    ],
    // Grain at ~2.5 %, overlay-blended, so the glows dither, not band.
    sceneGrain: Colors.white.withValues(alpha: 0.025),
    // ~98 % opaque: a hint of the scene glow tints the surface. The dark
    // surface sits ~6 % above the scene base so the superellipse corners
    // read (a #16161D card on #0A0A0F was edge-invisible).
    card: dark ? const Color(0xFA1C1D26) : const Color(0xFAFFFFFF),
    cardOpaque: dark ? const Color(0xFF1C1D26) : Colors.white,
    hairline: dark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.05),
    // Increase Contrast's card edge: ≥ 3:1 on the scene (light: black at
    // 60 %, 5.6:1 on #F5F5F7; it was 35 %, 2.42:1).
    hairlineHighContrast: dark
        ? Colors.white.withValues(alpha: 0.40)
        : Colors.black.withValues(alpha: 0.60),
    raisedHairline: dark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08),
    panelHairline: dark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.06),
    segmentTrack: dark ? const Color(0xFF252528) : const Color(0xFFE4E4E9),
    segmentThumb: dark ? const Color(0xFF3B3B40) : const Color(0xFFFFFFFF),
    // The segment greys: the lighter thumb in the dark theme, the track grey
    // in the light one.
    pillSelected: dark ? const Color(0xFF3B3B40) : const Color(0xFFE4E4E9),
    // The selected request in a two-pane list: framed in the accent
    // (mockup A).
    selectedFrame: accentFor(brightness, highContrast: highContrast),
    // Two panes (plan STY-04, mockup A): the Verify half is the pane
    // itself, lifted a hair off the scene from the seam to the rail, with a
    // faint line along the seam.
    paneTint: dark
        ? Colors.white.withValues(alpha: 0.03)
        : Colors.black.withValues(alpha: 0.025),
    seamLine: dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.07),
    // iOS system green and orange.
    success: const Color(0xFF34C759),
    // As text: system green on the dark card (7.6:1); on the light card it
    // is 2.2:1, so the light theme writes "Known IP" in the PIN tools'
    // text-safe green (5.97:1 on white, STY-07).
    successText: dark ? const Color(0xFF34C759) : const Color(0xFF137333),
    warning: const Color(0xFFFF9500),
    // The history's "Approved" (its icon and the word): the text-safe green
    // (Material green was 2.8:1 on white).
    approvedMark: dark ? const Color(0xFF34C759) : const Color(0xFF137333),
    // The swipe-to-delete icon on the error fill: the scheme's onError
    // (white on the dark theme's light error tone was 1.70:1).
    onDangerFill: seeded.onError,
    trustFrameAlpha: 0.5,
    unknownTrustAlpha: 0.6,
    statusTintAlpha: 0.12,
    noticeTintAlpha: 0.10,
    iconTileTintAlpha: 0.14,
    // The PIN tools' source-page colours, and text variants at ≥ 4.5:1 on
    // the card and on a 10–14 % tint (pin_colors_bidi_test.dart).
    pinOk: const Color(0xFF2EA043),
    pinWarning: const Color(0xFFD97706),
    pinDanger: const Color(0xFFD04848),
    pinInfo: const Color(0xFF4B6FFF),
    pinOkText: dark ? const Color(0xFF3FB950) : const Color(0xFF137333),
    pinWarningText: dark ? const Color(0xFFE89A3C) : const Color(0xFF9A4D00),
    pinInfoText: dark ? const Color(0xFF7C95FF) : const Color(0xFF2F4FD8),
    pinEmptyBorder: dark ? const Color(0xFF3F4756) : seeded.outlineVariant,
    // An empty cell's dot: ≥ 4.5:1 on the dark card too (5.3:1).
    pinEmptyText: dark ? const Color(0xFF8B93A5) : const Color(0xFF5A6273),
    panelBarrier: Colors.black.withValues(alpha: 0.24),
    lockVeil: dark ? Colors.black : Colors.white,
    lockVeilAlpha: dark ? 0.35 : 0.45,
    skeleton: (dark ? Colors.white : Colors.black).withValues(alpha: 0.10),
    // Floating, dark translucent SnackBar — the same in light and dark.
    snackBar: const Color(0xE61C1C22),
    onSnackBar: Colors.white,
    demoRibbon: Colors.deepOrange,
    brandTints: kBrowserBrandColors,
  );
  return AppTokens(
    style: style,
    brightness: brightness,
    colorScheme: colorSchemeFor(palette, brightness),
    palette: palette,
    shapes: const AppShapes(
      corner: CornerShape.superellipse,
      card: 26,
      strip: 22,
      rail: 24,
      menu: 20,
      pill: 20,
      overlay: 16,
      control: 14,
      snackBar: 14,
      banner: 12,
      segmented: 12,
      cell: 10,
      cellSmall: 8,
      chip: 4,
      indicator: 2,
      iconTileRatio: 0.3,
      // iOS's app-icon corner radius relative to the side (≈ 0.2237).
      brandMarkRatio: 0.2237,
      tile: 16,
      buttonRect: 8,
    ),
    text: AppTypography(
      uiFamily: null,
      mono: 'monospace',
      monoFallback: ['Menlo', 'Courier', 'Roboto Mono'],
      largeTitle: TypeScale.largeTitle,
      display: 30,
      title1: TypeScale.title1,
      heroDigit: 26,
      code: 24,
      title2: TypeScale.title2,
      title3: 20,
      emphasis: 18,
      headline: TypeScale.headline,
      callout: 16,
      subhead: TypeScale.subhead,
      body: 14,
      footnote: TypeScale.footnote,
      caption1: 12,
      caption2: TypeScale.caption2,
      micro: 9,
      medium: FontWeight.w500,
      semibold: FontWeight.w600,
      bold: FontWeight.w700,
      titleTracking: -0.5,
      codeTracking: 8,
      digitTracking: 1,
      digitTrackingWide: 2,
      labelStyle: components.label,
      labelTracking: components.label == LabelStyle.monoCaps ? 1.2 : 0,
      phraseTile: 23,
      eyebrowTracking: 0.8,
      barTitle: TypeScale.title1,
      barTitleWeight: FontWeight.w700,
    ),
    chrome: AppChrome(
      glass: true,
      // The edge-to-edge bar: thickness/lightIntensity make the refraction
      // rim that reads as a frame on a full-bleed bar, so they are zero — a
      // clean frosted blur with a stronger surface tint.
      barGlass: dark
          ? const LiquidGlassSettings(
              glassColor: Color(0xC612131A),
              blur: 18,
              thickness: 0,
              lightIntensity: 0,
              chromaticAberration: 0,
              saturation: 1.2,
            )
          : const LiquidGlassSettings(
              glassColor: Color(0xD6F2F4FA),
              blur: 18,
              thickness: 0,
              lightIntensity: 0,
              chromaticAberration: 0,
              saturation: 1.2,
            ),
      // Overlays: a translucent tint close to the theme's surface keeps
      // content readable (clear glass over a dimmed barrier reads as a
      // muddy veil).
      overlayGlass: dark
          ? const LiquidGlassSettings(
              glassColor: Color(0xB816161C), // ~72 % dark surface tint
              blur: 12,
              thickness: 22,
              lightIntensity: 0.55,
              refractiveIndex: 1.25,
              chromaticAberration: 0.015,
              saturation: 1.35,
            )
          : const LiquidGlassSettings(
              glassColor: Color(0xC2F6F8FC), // ~76 % light surface tint
              blur: 12,
              thickness: 22,
              lightIntensity: 0.6,
              refractiveIndex: 1.25,
              chromaticAberration: 0.015,
              saturation: 1.35,
            ),
      barQuality: GlassQuality.premium,
      pillQuality: GlassQuality.standard,
      overlayBackingAlpha: 0.98,
      edgeAlpha: 0.45,
    ),
    elevation: AppElevation(
      card: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.30 : 0.12),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
      strip: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
      brandMark: Colors.black.withValues(alpha: dark ? 0.35 : 0.14),
      snackBar: 6,
    ),
    density: const AppDensity(
      cardPadding: EdgeInsets.all(16),
      listCardMargin: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      historyCardPadding: EdgeInsets.all(12),
      stripPadding: EdgeInsetsDirectional.fromSTEB(14, 8, 14, 10),
      noticePadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      phraseTilePadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      phraseTilePaddingDense: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      phraseTileGap: 8,
      phraseChipPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      phraseChipGap: 4,
      snackBarInset: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      paneTilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      paneTilePaddingDense: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      rowPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      paneButtonHeight: 52,
    ),
    components: AppComponents(
      phrase: components.phrase,
      requestList: components.requestList,
      buttons: components.buttons,
      segmented: components.segmented,
      // Folded (dense) PIN tools: the result framed in the accent
      // (mockup A-folded-pin).
      resultAccentFrame: true,
    ),
  );
}

/// Night Glass's component variants: numbered tiles, cards, pills, a flat
/// track, sentence-case labels.
const ({
  PhraseLayout phrase,
  RequestListLayout requestList,
  ButtonShape buttons,
  SegmentedStyle segmented,
  LabelStyle label,
}) _variants = (
  phrase: PhraseLayout.tiles,
  requestList: RequestListLayout.cards,
  buttons: ButtonShape.pill,
  segmented: SegmentedStyle.track,
  label: LabelStyle.sentence,
);
