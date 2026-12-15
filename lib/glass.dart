import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'layout/adaptive.dart';

/// The app's single motion feel: an underdamped spring (ζ=0.8) with a
/// barely-there overshoot. Use this everywhere instead of Curves.* so all
/// motion shares one physical character.
class AppSpringCurve extends Curve {
  const AppSpringCurve();

  static const _zeta = 0.8;
  static const _omega = 12.0;

  @override
  double transformInternal(double t) {
    final od = _omega * math.sqrt(1 - _zeta * _zeta);
    return 1 -
        math.exp(-_zeta * _omega * t) *
            (math.cos(od * t) + (_zeta * _omega / od) * math.sin(od * t));
  }
}

const appSpring = AppSpringCurve();

/// Status-bar style for a theme [brightness]: dark icons and text on the
/// light theme, light ones on the dark theme, over a transparent bar (the
/// scene shows through). Status bar only, like AppBar's own default, so the
/// system navigation bar keeps its platform handling.
SystemUiOverlayStyle systemOverlayStyleFor(Brightness brightness) =>
    brightness == Brightness.dark
        ? const SystemUiOverlayStyle(
            statusBarColor: Color(0x00000000),
            // Android: icon colour; iOS: the bar's background brightness.
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          )
        : const SystemUiOverlayStyle(
            statusBarColor: Color(0x00000000),
            statusBarIconBrightness: Brightness.dark,
            statusBarBrightness: Brightness.light,
          );

/// Press-feedback wrapper: scales to 0.97 while pressed, springs back on
/// release. Uses [Listener] so it never competes with the child's own tap
/// handling. Honours Reduce Motion.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child});

  final Widget child;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? 0.97 : 1.0,
        duration:
            instant ? Duration.zero : Duration(milliseconds: _down ? 90 : 350),
        curve: appSpring,
        child: widget.child,
      ),
    );
  }
}

/// Opaque content-layer card.
///
/// iOS 26 grammar: glass is ONLY the navigation/overlay layer — content
/// (request cards, lists, fields) stays opaque. Superellipse geometry
/// matches the glass overlays' shapes, a 0.5px light hairline fakes
/// top-light, and a large soft shadow lifts the card off the scene
/// background.
class ContentCard extends StatelessWidget {
  const ContentCard({
    super.key,
    required this.child,
    this.margin,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
    this.borderWidth,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry padding;

  /// When set, replaces the default hairline with a coloured frame (e.g. the
  /// pending-request trust border: green/red/grey). Null = default hairline.
  final Color? borderColor;
  final double? borderWidth;

  static const radius = 26.0;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Increase Contrast (DUO-33): the hairline becomes a visible edge.
    final contrast = MediaQuery.highContrastOf(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: ShapeDecoration(
        // ~98% opaque: a hint of the scene glow tints the surface without
        // needing a backdrop shader. Dark surface sits ~6% above the scene
        // base so the superellipse corners actually read (on #0A0A0F a
        // #16161D card was edge-invisible — only the top hairline showed).
        color: dark ? const Color(0xFA1C1D26) : const Color(0xFAFFFFFF),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(
            width: borderWidth ?? 0.5,
            color: borderColor ??
                (dark
                    ? Colors.white.withValues(alpha: contrast ? 0.40 : 0.10)
                    : Colors.black.withValues(alpha: contrast ? 0.35 : 0.05)),
          ),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.30 : 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Shared Liquid Glass look for the app's frosted surfaces (settings sheet,
/// request cards, …), tuned per theme brightness.
///
/// The glassColor tint is what keeps content readable: pure transparent glass
/// over a dimmed modal barrier reads as a muddy grey veil, so each theme gets
/// a translucent surface tint close to its own surface color instead.
/// Glass tuned for the edge-to-edge top bar. `thickness`/`lightIntensity`
/// create the refraction rim that, on a full-bleed bar, reads as an ugly
/// frame — so they're near-zero here: a clean frosted blur with a stronger
/// surface tint instead of a rimmed glass panel.
LiquidGlassSettings barGlassFor(Brightness brightness) =>
    brightness == Brightness.dark
        ? const LiquidGlassSettings(
            glassColor: Color(0xC612131A), // stronger tint, no visible rim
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
          );

LiquidGlassSettings appGlassFor(Brightness brightness) =>
    brightness == Brightness.dark
        ? const LiquidGlassSettings(
            glassColor: Color(0xB816161C), // ~72% dark surface tint
            blur: 12,
            thickness: 22,
            lightIntensity: 0.55,
            refractiveIndex: 1.25,
            chromaticAberration: 0.015,
            saturation: 1.35,
          )
        : const LiquidGlassSettings(
            glassColor: Color(0xC2F6F8FC), // ~76% light surface tint
            blur: 12,
            thickness: 22,
            lightIntensity: 0.6,
            refractiveIndex: 1.25,
            chromaticAberration: 0.015,
            saturation: 1.35,
          );

/// Whether the navigation and overlay glass is drawn as an opaque surface
/// (plan DUO-33): the system's Reduce Transparency (reported by the iPhone
/// Duo bridge, [AdaptiveLayout.reduceTransparency]) or Increase Contrast
/// ([MediaQuery.highContrastOf]). Content is opaque anyway.
bool solidChromeOf(BuildContext context) =>
    (AdaptiveScope.maybeOf(context)?.reduceTransparency ?? false) ||
    MediaQuery.highContrastOf(context);

/// The opaque stand-in for glass tuned with [settings]: its own tint at full
/// opacity, so the bar keeps its colour, only without the see-through.
Color solidChromeColor(LiquidGlassSettings settings) =>
    settings.glassColor.withValues(alpha: 1);

/// The backing of a glass overlay that holds content (the Settings side
/// panel): [settings]' tint at ~98 % — content is opaque in this design, like
/// [ContentCard] — so a bright control behind the overlay (the blue Approve
/// button) does not read through the glass as a blurred blob. The glass
/// stays underneath for its edge; under Reduce Transparency the surface is
/// fully opaque anyway ([ChromeSurface]).
Color overlayBackingColor(LiquidGlassSettings settings) =>
    solidChromeColor(settings).withValues(alpha: 0.98);

/// The 1 pt line Increase Contrast draws where chrome meets content.
Color chromeEdgeColor(ColorScheme cs) => cs.onSurface.withValues(alpha: 0.45);

/// [style] as a [Text] would paint it under the system's Bold Text: text
/// measured with a [TextPainter] must use this, or it comes out narrower
/// than the label it measures (DUO-33).
TextStyle withSystemBold(BuildContext context, TextStyle style) =>
    MediaQuery.boldTextOf(context)
        ? style.merge(const TextStyle(fontWeight: FontWeight.bold))
        : style;

/// A glass navigation or overlay surface ([GlassContainer] with exactly
/// these arguments), drawn opaque when [solidChromeOf] says so: the glass
/// tint at full opacity, plus a 1 pt edge under Increase Contrast (the
/// bottom of a rectangular, edge-to-edge bar; the outline of a rounded
/// one).
class ChromeSurface extends StatelessWidget {
  const ChromeSurface({
    super.key,
    required this.settings,
    this.shape = const LiquidRoundedSuperellipse(borderRadius: 16),
    this.useOwnLayer = false,
    this.quality,
    this.clipBehavior = Clip.none,
    required this.child,
  });

  final LiquidGlassSettings settings;
  final LiquidShape shape;
  final bool useOwnLayer;
  final GlassQuality? quality;
  final Clip clipBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!solidChromeOf(context)) {
      return GlassContainer(
        shape: shape,
        useOwnLayer: useOwnLayer,
        quality: quality,
        settings: settings,
        clipBehavior: clipBehavior,
        child: child,
      );
    }
    final contrast = MediaQuery.highContrastOf(context);
    final edge = contrast
        ? BorderSide(color: chromeEdgeColor(Theme.of(context).colorScheme))
        : BorderSide.none;
    ShapeBorder outline(BorderSide side) => switch (shape) {
          LiquidRoundedSuperellipse(:final borderRadius) =>
            RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(borderRadius), side: side),
          LiquidRoundedRectangle(:final borderRadius) when borderRadius > 0 =>
            RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(borderRadius), side: side),
          _ => Border(bottom: side),
        };
    final plain = outline(BorderSide.none);
    // The edge is painted over the surface, not inside it: a border would
    // pad the child and squeeze the fixed-height bar.
    Widget surface = DecoratedBox(
      decoration:
          ShapeDecoration(color: solidChromeColor(settings), shape: plain),
      child: child,
    );
    if (contrast) {
      surface = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(shape: outline(edge)),
        child: surface,
      );
    }
    if (clipBehavior == Clip.none) return surface;
    if (plain is Border) {
      return ClipRect(clipBehavior: clipBehavior, child: surface);
    }
    return ClipPath(
      clipper: ShapeBorderClipper(
          shape: plain, textDirection: Directionality.maybeOf(context)),
      clipBehavior: clipBehavior,
      child: surface,
    );
  }
}
