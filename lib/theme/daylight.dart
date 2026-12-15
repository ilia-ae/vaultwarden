/// Daylight (plan STY-06, canvas direction C): light-first, calm and roomy.
/// White content on a cool grey scene (light) or warm-neutral charcoal
/// surfaces (dark — soft, never pure black); a larger type scale and
/// generous padding; continuous corners; capsule controls and full-width
/// pill buttons with Approve on top; the fingerprint phrase as a sentence
/// in a tinted box; a PIN tool's result on an inverse card.
///
/// Chrome is opaque, not glass: content here is the hero and the scene is
/// a flat field without glows, so a frosted bar would show nothing but a
/// blur of white cards — an opaque bar and a floating, shadowed rail read
/// the same at a glance (mockup C's rail is 85 % white), cost no backdrop
/// shader, and look identical under Reduce Transparency.
///
/// Every text pair here clears WCAG AA (test/theme/contrast_test.dart).
library;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_colors.dart';
import 'app_tokens.dart';
import 'console.dart' show kAppMonoFamily, kAppMonoFallback;

/// Daylight in [brightness].
AppTokens daylightTokens(Brightness brightness, {bool highContrast = false}) {
  final dark = brightness == Brightness.dark;

  // Light: a cool grey scene, white surfaces, ink with a hint of blue.
  // Dark: soft warm charcoal, surfaces lifted by tone (not by glows).
  final scene = dark ? const Color(0xFF1B1A19) : const Color(0xFFF2F3F6);
  final surface = dark ? const Color(0xFF262523) : const Color(0xFFFFFFFF);
  final raised = dark ? const Color(0xFF32302D) : const Color(0xFFF0F1F4);
  final track = dark ? const Color(0xFF302E2B) : const Color(0xFFE4E6EC);
  final thumb = dark ? const Color(0xFF4A4743) : const Color(0xFFFFFFFF);
  final hairline = dark ? const Color(0xFF3A3835) : const Color(0xFFE2E4EA);
  final strongLine = dark ? const Color(0xFF55524D) : const Color(0xFFCDD0D8);
  final ink = dark ? const Color(0xFFF3F1EE) : const Color(0xFF121318);
  final inkSecondary = dark ? const Color(0xFFADA9A2) : const Color(0xFF5B6070);

  // The accent: a clear, slightly deep blue whose white label reads at
  // ≥ 4.5:1; Increase Contrast takes Apple's accessible variants.
  final accent = highContrast
      ? accentFor(brightness, highContrast: true)
      : dark
          ? const Color(0xFF2F6FE8)
          : const Color(0xFF0A6CFF);
  final onAccent =
      highContrast ? onAccentFor(brightness, highContrast: true) : Colors.white;

  final success = dark ? const Color(0xFF6CC48A) : const Color(0xFF1E8E3E);
  final successText = dark ? const Color(0xFF6CC48A) : const Color(0xFF116329);
  // Warnings in amber, clearly apart from the red of errors and Deny.
  final warning = dark ? const Color(0xFFE8A55A) : const Color(0xFFB45309);
  final warningText = dark ? const Color(0xFFE8A55A) : const Color(0xFF92400E);
  final danger = dark ? const Color(0xFFF2766B) : const Color(0xFFC4281C);
  final info = dark ? const Color(0xFF86A9F0) : const Color(0xFF0A4FBF);

  final palette = AppPalette(
    seed: accent,
    schemeVariant: DynamicSchemeVariant.neutral,
    surfaceContainer: surface,
    accent: accent,
    onAccent: onAccent,
    textPrimary: ink,
    textSecondary: inkSecondary,
    mutedLabelAlpha: dark ? 0.66 : 0.70,
    mutedLabelAlphaHighContrast: 0.88,
    surface: surface,
    surfaceRaised: raised,
    outline: strongLine,
    outlineVariant: hairline,
    danger: danger,
    onDanger: dark ? const Color(0xFF1B1A19) : Colors.white,
    sceneBase: scene,
    sceneGlows: const [],
    sceneGrain: null,
    card: surface,
    cardOpaque: surface,
    // Cards are lifted by their shadow; the hairline only keeps a white
    // card's edge on a white pane.
    hairline: dark ? const Color(0xFF34322F) : const Color(0x0F121318),
    hairlineHighContrast:
        dark ? const Color(0xFFADA9A2) : const Color(0xFF5B6070),
    raisedHairline: hairline,
    panelHairline: hairline,
    segmentTrack: track,
    segmentThumb: thumb,
    pillSelected: dark ? const Color(0xFF2B3A55) : const Color(0xFFE8F0FF),
    // The selected request: framed in the accent (mockup C).
    selectedFrame: accent,
    // Two panes (mockup C): the Verify half is a white sheet beside the
    // grey list, a hairline at the seam.
    paneTint: surface,
    seamLine: hairline,
    success: success,
    successText: successText,
    warning: warning,
    // The history's "Approved" is text too: the text-safe green.
    approvedMark: successText,
    // Dark ink on the light dark-theme red (6:1), white on the deep one.
    onDangerFill: dark ? const Color(0xFF1B1A19) : Colors.white,
    trustFrameAlpha: 0.9,
    unknownTrustAlpha: 1,
    statusTintAlpha: 0.12,
    noticeTintAlpha: 0.08,
    iconTileTintAlpha: 0.12,
    pinOk: success,
    pinWarning: warning,
    pinDanger: danger,
    pinInfo: info,
    pinOkText: successText,
    pinWarningText: warningText,
    pinInfoText: info,
    pinEmptyBorder: strongLine,
    pinEmptyText: inkSecondary,
    panelBarrier: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
    lockVeil: scene,
    lockVeilAlpha: 0.55,
    skeleton: ink.withValues(alpha: 0.07),
    snackBar: dark ? const Color(0xFFF3F1EE) : const Color(0xFF121318),
    onSnackBar: dark ? const Color(0xFF1B1A19) : Colors.white,
    demoRibbon: Colors.deepOrange,
    // Calm, neutral device tiles (mockup C): no brand colours.
    brandTints: const {},
    // Fields: a step darker than the raised grey, so the box reads on the
    // white card (light); the raised tone in the dark.
    fieldFill: dark ? raised : const Color(0xFFE8EAEF),
    // A PIN result's inverse card (mockup C): on the dark page a softer,
    // warm paper instead of white; on the light page a cool ink, not the
    // warm charcoal.
    inverseCard: dark ? const Color(0xFF121318) : const Color(0xFFE9E6E1),
  );

  LiquidGlassSettings flat(Color c) => LiquidGlassSettings(
        glassColor: c,
        blur: 0,
        thickness: 0,
        lightIntensity: 0,
        chromaticAberration: 0,
      );

  final shadowInk = dark ? Colors.black : const Color(0xFF121318);
  return AppTokens(
    style: AppStyle.daylight,
    brightness: brightness,
    colorScheme: colorSchemeFor(palette, brightness),
    palette: palette,
    shapes: const AppShapes(
      corner: CornerShape.superellipse,
      card: 28,
      strip: 24,
      rail: 24,
      menu: 22,
      pill: 22,
      overlay: 28,
      control: 16,
      snackBar: 18,
      banner: 16,
      segmented: 22,
      cell: 14,
      cellSmall: 10,
      chip: 10,
      indicator: 2,
      iconTileRatio: 0.32,
      brandMarkRatio: 0.2237,
      tile: 22,
      buttonRect: 14,
    ),
    text: const AppTypography(
      uiFamily: null,
      mono: kAppMonoFamily,
      monoFallback: kAppMonoFallback,
      largeTitle: 36,
      display: 34,
      title1: 32,
      heroDigit: 30,
      code: 26,
      title2: 26,
      title3: 22,
      emphasis: 20,
      headline: 18,
      callout: 17,
      subhead: 16,
      body: 15,
      footnote: 14,
      caption1: 13,
      caption2: 12,
      micro: 10,
      medium: FontWeight.w500,
      semibold: FontWeight.w600,
      // w700, not heavier: iOS Bold Text sets text in w700 (Flutter's
      // boldText), which would make a w800 title lighter.
      bold: FontWeight.w700,
      titleTracking: -0.6,
      codeTracking: 6,
      digitTracking: 1,
      digitTrackingWide: 2,
      labelStyle: LabelStyle.sentence,
      labelTracking: 0,
      phraseTile: 26,
      eyebrowTracking: 0,
      barTitle: 32,
      barTitleWeight: FontWeight.w700,
      materialDelta: 1,
      eyebrowCaps: false,
    ),
    chrome: AppChrome(
      glass: false,
      barGlass: flat(scene),
      railGlass: flat(surface),
      overlayGlass: flat(surface),
      barQuality: GlassQuality.standard,
      pillQuality: GlassQuality.standard,
      overlayBackingAlpha: 1,
      edgeAlpha: 0.45,
      // Tight: the rail's column leaves it a few points each side.
      flatShadows: [
        BoxShadow(
          color: shadowInk.withValues(alpha: dark ? 0.40 : 0.08),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    elevation: AppElevation(
      card: [
        BoxShadow(
          color: shadowInk.withValues(alpha: dark ? 0.30 : 0.05),
          blurRadius: 3,
          offset: const Offset(0, 1),
        ),
        BoxShadow(
          color: shadowInk.withValues(alpha: dark ? 0.20 : 0.05),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
      strip: [
        BoxShadow(
          color: shadowInk.withValues(alpha: dark ? 0.45 : 0.14),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
      brandMark: shadowInk.withValues(alpha: dark ? 0.35 : 0.12),
      snackBar: 4,
    ),
    density: const AppDensity(
      cardPadding: EdgeInsets.all(20),
      listCardMargin: EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      historyCardPadding: EdgeInsets.all(16),
      stripPadding: EdgeInsetsDirectional.fromSTEB(18, 12, 18, 14),
      noticePadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      phraseTilePadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      phraseTilePaddingDense:
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      phraseTileGap: 10,
      phraseChipPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      phraseChipGap: 6,
      snackBarInset: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      paneTilePadding: EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      paneTilePaddingDense: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      rowPadding: EdgeInsets.all(16),
      paneButtonHeight: 56,
    ),
    components: const AppComponents(
      phrase: PhraseLayout.sentence,
      requestList: RequestListLayout.cards,
      buttons: ButtonShape.pill,
      segmented: SegmentedStyle.capsule,
      inverseResult: true,
      stackDecision: true,
      filledFields: true,
      capsuleChips: false,
      askCopy: true,
      railIndicator: RailIndicator.pill,
    ),
  );
}
