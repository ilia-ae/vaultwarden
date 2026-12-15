import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_tokens.dart';

/// Full-screen scene background that sits under every screen.
///
/// Glass overlays only read as glass over a rich backdrop — on a flat
/// surface the refraction is invisible. The scene is a near-black (or
/// near-white) base with two STATIC radial glows plus a subtle noise
/// grain that dithers away gradient banding. Nothing animates here, and
/// the whole scene lives inside a [RepaintBoundary], so scrolling content
/// above never repaints it.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppTokens.of(context).palette;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(
          child: RepaintBoundary(child: _Scene(palette: palette)),
        ),
        child,
      ],
    );
  }
}

class _Scene extends StatefulWidget {
  const _Scene({required this.palette});

  final AppPalette palette;

  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> {
  static ui.Image? _noise; // decoded once per process, shared

  @override
  void initState() {
    super.initState();
    _loadNoise();
  }

  Future<void> _loadNoise() async {
    if (_noise != null) return;
    final data = await rootBundle.load('assets/textures/noise128.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    if (mounted) setState(() => _noise = frame.image);
    codec.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ScenePainter(palette: widget.palette, noise: _noise),
      size: Size.infinite,
    );
  }
}

/// What the background glows' radii scale with: the window's short side
/// (its width on a phone in portrait, so those are unchanged).
@visibleForTesting
double glowReach(Size size) => size.shortestSide;

class _ScenePainter extends CustomPainter {
  _ScenePainter({required this.palette, required this.noise});

  final AppPalette palette;
  final ui.Image? noise;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = palette.sceneBase);

    // Static radial glows ([AppPalette.sceneGlows]). Their size follows the
    // SHORT side: on a wide window (landscape, the iPhone Duo's inner
    // display, iPad) they keep the same balance as on a phone in portrait
    // instead of flooding the screen.
    final reach = glowReach(size);
    for (final glow in palette.sceneGlows) {
      _glow(canvas, rect,
          center:
              Offset(size.width * glow.center.dx, size.height * glow.center.dy),
          radius: reach * glow.reach,
          color: glow.color,
          opacity: glow.opacity);
    }

    // Grain: tiled noise composited with overlay blend at ~2.5% so the
    // gradients dither instead of banding.
    final n = noise;
    final grain = palette.sceneGrain;
    if (n != null && grain != null) {
      final layerPaint = Paint()
        ..blendMode = BlendMode.overlay
        ..color = grain;
      canvas.saveLayer(rect, layerPaint);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ImageShader(
            n,
            TileMode.repeated,
            TileMode.repeated,
            Matrix4.identity().storage,
          ),
      );
      canvas.restore();
    }
  }

  void _glow(Canvas canvas, Rect rect,
      {required Offset center,
      required double radius,
      required Color color,
      required double opacity}) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color.withValues(alpha: opacity), color.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      old.palette != palette || old.noise != noise;
}
