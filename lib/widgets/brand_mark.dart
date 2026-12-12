import 'package:flutter/material.dart';

/// The app's icon as the brand mark inside the app (plan DUO-38): the
/// launcher icon's own artwork, clipped to the continuous-corner shape iOS
/// gives app icons. The artwork itself has no corner radius (the system
/// masks the real icon), so the shape is applied here.
///
/// Decorative: the screen says the app's name in text next to it.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 72});

  /// Side of the square, in logical points.
  final double size;

  /// The icon artwork (1024 px, full bleed, no corner radius).
  static const String asset = 'assets/icon/vault_approver_1024.png';

  /// iOS's app-icon corner radius relative to the side (≈ 0.2237).
  static const double cornerRatio = 0.2237;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(size * cornerRatio);
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: RoundedSuperellipseBorder(borderRadius: radius),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.35 : 0.14),
              blurRadius: size / 4,
              offset: Offset(0, size / 18),
            ),
          ],
        ),
        child: ClipRSuperellipse(
          borderRadius: radius,
          child: Image.asset(
            asset,
            width: size,
            height: size,
            filterQuality: FilterQuality.medium,
          ),
        ),
      ),
    );
  }
}
