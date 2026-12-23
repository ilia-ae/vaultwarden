// Decorative motion (DESIGN.md §3.8, §13 A10): staggered entrances, the
// listening pulse, pops, the fade-through of the inner display's right page.
//
// Security motion is not here and is never switched off by [Motion]: the
// arming sweep of the decision guard, the lock reveal, the Touch ID cue.
// Nothing here moves a control under the finger: entrances run once, when a
// view appears, and end before Verify's 500 ms arming sweep does.
import 'dart:async';
import 'dart:math' as math;

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../theme/ds.dart';

/// The switch for decorative motion.
abstract final class Motion {
  /// Off in widget tests (`test/flutter_test_config.dart`) and in store
  /// screenshot builds: every effect shows its end state at once, so
  /// layouts and captures are the same frame after frame.
  static bool enabled = true;

  /// Decorative motion runs here: [enabled] and no Reduce Motion.
  static bool on(BuildContext context) =>
      enabled && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
}

// ─────────────────────────────── Entrances ───────────────────────────────────

/// Plays a staggered entrance for the [EntranceItem]s under it: once when
/// it first appears, and again when [replayKey] changes (another request
/// on the same Verify). Items keep one widget structure from the first
/// frame to the last, so a field moved between them keeps its keyboard.
class EntranceScope extends StatefulWidget {
  const EntranceScope({super.key, required this.child, this.replayKey});

  final Widget child;
  final Object? replayKey;

  /// The entrance's 0 → 1 timeline; complete when there is no scope.
  static Animation<double> of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_EntranceInherited>()
          ?.animation ??
      kAlwaysCompleteAnimation;

  /// The whole entrance: the last staggered block's start plus one fade.
  static Duration get total =>
      DsMotion.stagger * DsMotion.staggerCap + DsMotion.enter;

  @override
  State<EntranceScope> createState() => _EntranceScopeState();
}

class _EntranceScopeState extends State<EntranceScope>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  bool _started = false;

  AnimationController _controller() =>
      _c ??= AnimationController(vsync: this, duration: EntranceScope.total);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.on(context)) _controller().forward(from: 0);
  }

  @override
  void didUpdateWidget(EntranceScope old) {
    super.didUpdateWidget(old);
    if (old.replayKey != widget.replayKey && Motion.on(context)) {
      _controller().forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _EntranceInherited(
        animation: _c ?? kAlwaysCompleteAnimation,
        child: widget.child,
      );
}

class _EntranceInherited extends InheritedWidget {
  const _EntranceInherited({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_EntranceInherited old) => old.animation != animation;
}

/// One block of an [EntranceScope]: fades in and rises [DsMotion.enterRise]
/// in its slot of the stagger. Outside a scope it is its child as is.
class EntranceItem extends StatelessWidget {
  const EntranceItem(
      {super.key, required this.index, required this.child, this.scaleFrom});

  /// Position in the stagger (0 first); past [DsMotion.staggerCap] blocks
  /// enter together.
  final int index;
  final Widget child;

  /// Also grows from this scale (the phrase words, [DsMotion.wordFrom]).
  final double? scaleFrom;

  /// The block's own 0 → 1 inside the scope's timeline.
  static double localT(int index, double t) {
    final total = EntranceScope.total.inMicroseconds;
    final start =
        DsMotion.stagger.inMicroseconds * math.min(index, DsMotion.staggerCap);
    final end = start + DsMotion.enter.inMicroseconds;
    final at = t * total;
    if (at <= start) return 0;
    if (at >= end) return 1;
    return DsMotion.enterCurve.transform((at - start) / (end - start));
  }

  @override
  Widget build(BuildContext context) {
    final a = EntranceScope.of(context);
    return AnimatedBuilder(
      animation: a,
      child: child,
      builder: (context, child) {
        final t = localT(index, a.value);
        final from = scaleFrom;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          // Screen readers find the block from its first frame.
          alwaysIncludeSemantics: true,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * DsMotion.enterRise),
            child: from == null
                ? child
                : Transform.scale(scale: from + (1 - from) * t, child: child),
          ),
        );
      },
    );
  }
}

// ──────────────────────────────── Pops ───────────────────────────────────────

/// Pops its child (scale [DsMotion.popFrom] → 1, a slight overshoot) each
/// time [value] changes: a newly selected tab symbol, a new badge count,
/// an outcome tile.
class PopOnChange extends StatelessWidget {
  const PopOnChange({
    super.key,
    required this.value,
    required this.child,
    this.active = true,
  });

  final Object? value;
  final Widget child;

  /// False: no pop (an unselected tab).
  final bool active;

  @override
  Widget build(BuildContext context) {
    if (!active || !Motion.on(context)) return child;
    return child.animate(key: ValueKey(value)).scaleXY(
          begin: DsMotion.popFrom,
          end: 1,
          duration: DsMotion.pop,
          curve: DsMotion.overshoot,
        );
  }
}

/// Fades and rises its child in once, after [delay] (the steps of the
/// listening page).
class FadeUpOnce extends StatelessWidget {
  const FadeUpOnce(
      {super.key, required this.child, this.delay = Duration.zero});

  final Widget child;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    if (!Motion.on(context)) return child;
    return child
        .animate(delay: delay)
        .fadeIn(duration: DsMotion.enter, curve: DsMotion.enterCurve)
        .moveY(
            begin: DsMotion.enterRise,
            end: 0,
            duration: DsMotion.enter,
            curve: DsMotion.enterCurve);
  }
}

/// The "Listening" glyph breathing (opacity 1 ↔ [DsMotion.liveLow]) when
/// it appears, while the app really listens; still when motion is off.
class LiveGlyph extends StatelessWidget {
  const LiveGlyph({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!Motion.on(context)) return child;
    // A few breaths, then at rest (full opacity): no endless loop.
    return child
        .animate(
            onPlay: (c) =>
                c.repeat(reverse: true, count: DsMotion.liveBreaths * 2))
        .fade(
            begin: 1,
            end: DsMotion.liveLow,
            duration: DsMotion.live,
            curve: Curves.easeInOut);
  }
}

/// Turns its child clockwise, a turn per [DsMotion.spin], while [spinning]
/// (the "Check now" arrow while a check runs); comes to rest upright.
class SpinGlyph extends StatefulWidget {
  const SpinGlyph({super.key, required this.child, required this.spinning});

  final Widget child;
  final bool spinning;

  @override
  State<SpinGlyph> createState() => _SpinGlyphState();
}

class _SpinGlyphState extends State<SpinGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: DsMotion.spin);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SpinGlyph old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.spinning && Motion.on(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else if (_c.isAnimating) {
      // Finish the turn, then rest.
      _c.forward().whenCompleteOrCancel(() {
        if (mounted) _c.value = 0;
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RotationTransition(turns: _c, child: widget.child);
}

/// A countdown whose changed characters roll up into place ("4:32" →
/// "4:31": only the 2 rolls). Plain text when motion is off.
class RollingText extends StatelessWidget {
  const RollingText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    if (!Motion.on(context)) return Text(text, maxLines: 1, style: style);
    final chars = text.characters.toList();
    return ExcludeSemantics(
      child: ClipRect(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, ch) in chars.indexed)
            AnimatedSwitcher(
              duration: DsMotion.roll,
              switchInCurve: DsMotion.enterCurve,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (child, a) {
                final incoming = child.key == ValueKey('$i$ch');
                return SlideTransition(
                  position: Tween(
                          begin: Offset(0, incoming ? 0.6 : -0.6),
                          end: Offset.zero)
                      .animate(a),
                  child: FadeTransition(opacity: a, child: child),
                );
              },
              layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.center,
                  children: [...previous, if (current != null) current]),
              child:
                  Text(ch, key: ValueKey('$i$ch'), maxLines: 1, style: style),
            ),
        ]),
      ),
    );
  }
}

/// Shakes its child sideways once each time [trigger] changes to a new
/// non-null value (the type-word field refusing a wrong word). The child
/// keeps one widget structure throughout (a field keeps its keyboard).
class ShakeOnChange extends StatefulWidget {
  const ShakeOnChange({super.key, required this.trigger, required this.child});

  final Object? trigger;
  final Widget child;

  @override
  State<ShakeOnChange> createState() => _ShakeOnChangeState();
}

class _ShakeOnChangeState extends State<ShakeOnChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: DsMotion.shake);

  @override
  void didUpdateWidget(ShakeOnChange old) {
    super.didUpdateWidget(old);
    if (widget.trigger != null &&
        widget.trigger != old.trigger &&
        Motion.on(context)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = _c.value;
          // Five swings a second, dying away.
          final seconds = t * DsMotion.shake.inMicroseconds / 1e6;
          final dx = _c.isAnimating
              ? math.sin(seconds * 5 * 2 * math.pi) *
                  DsMotion.shakeReach *
                  (1 - t)
              : 0.0;
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
      );
}

// ─────────────────────────── Shared axis (compact) ───────────────────────────

/// Compact push / pop (§13 A11): the page slides along the reading axis
/// and fades through (the `animations` package's shared-axis transition).
/// [fill] paints under the outgoing page.
PageTransitionSwitcherTransitionBuilder sharedAxisX(Color fill) =>
    (child, primary, secondary) => SharedAxisTransition(
          animation: primary,
          secondaryAnimation: secondary,
          transitionType: SharedAxisTransitionType.horizontal,
          fillColor: fill,
          child: child,
        );

/// [fadeThrough] for a [PageTransitionSwitcher] (a compact tab switch, a
/// request to the next one): opacity only, nothing changes place.
Widget fadeThroughPage(
        Widget child, Animation<double> primary, Animation<double> secondary) =>
    FadeTransition(
      opacity: CurvedAnimation(
          parent: primary,
          curve: const Interval(0.3, 1, curve: Curves.easeOut)),
      child: FadeTransition(
        opacity: ReverseAnimation(
            CurvedAnimation(parent: secondary, curve: const Interval(0, 0.3))),
        child: child,
      ),
    );

// ─────────────────────────── Fade through (inner) ────────────────────────────

/// A page swap (§13 A10): the old page fades out in the first third of the
/// swap, the new one fades in after it. Opacity only: nothing changes
/// place, so Deny and Approve stay where the finger is (the dock is part of
/// the page). Reduce Motion / motion off: the plain cross-fade of §3.8.
AnimatedSwitcherTransitionBuilder fadeThrough(Key currentKey) =>
    (child, animation) {
      final incoming = child.key == currentKey;
      return FadeTransition(
        // Outgoing runs 1 → 0: gone by the first 30 % of the swap.
        opacity: CurvedAnimation(
            parent: animation,
            curve: incoming
                ? const Interval(0.3, 1, curve: Curves.easeOut)
                : const Interval(0.7, 1)),
        child: child,
      );
    };

// ───────────────────────────── Listening pulse ───────────────────────────────

/// Two soft rings leaving a status tile, half a period apart: the app is
/// listening (§13 A10). Neutral colour (R5: no blue for status). They run
/// [DsMotion.pulseCycles] times when the face appears, then one ring beats
/// every [DsMotion.heartbeat] (§13 A11; no frames in between). Only
/// while they move: none under Reduce Motion, in tests and store captures
/// (a still ring reads as a frame), none when [active] is false (offline:
/// nothing to claim).
class PulseRings extends StatefulWidget {
  const PulseRings({
    super.key,
    required this.child,
    required this.size,
    this.active = true,
  });

  /// The tile (48 on a status face).
  final Widget child;
  final double size;
  final bool active;

  @override
  State<PulseRings> createState() => _PulseRingsState();
}

class _PulseRingsState extends State<PulseRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: DsMotion.pulse);

  /// The rings have had their [DsMotion.pulseCycles] for this showing.
  bool _ran = false;

  /// The next heartbeat (one ring) after the first cycles; and whether the
  /// one running now is a heartbeat.
  Timer? _next;
  bool _beat = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PulseRings old) {
    super.didUpdateWidget(old);
    // Listening again (back online): the rings run once more.
    if (!old.active && widget.active) _ran = false;
    _sync();
  }

  void _sync() {
    final run = widget.active && Motion.on(context);
    if (!run) {
      _next?.cancel();
      _next = null;
      if (_c.isAnimating) _c.stop();
      return;
    }
    if (_ran) return;
    _ran = true;
    _beat = false;
    _c.repeat(count: DsMotion.pulseCycles).whenCompleteOrCancel(_rest);
  }

  /// At rest until the next heartbeat: no frames in between.
  void _rest() {
    if (!mounted) return;
    setState(() {});
    _next?.cancel();
    _next = Timer(DsMotion.heartbeat, () {
      if (!mounted || !widget.active || !Motion.on(context)) return;
      setState(() => _beat = true);
      _c.forward(from: 0).whenCompleteOrCancel(_rest);
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || !_c.isAnimating) return widget.child;
    final c = Ds.of(context).colors;
    final radius = DsRadius.tile(widget.size).topLeft.x;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _RingsPainter(
            t: _c, color: c.label2, radius: radius, single: _beat),
        child: widget.child,
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(
      {required this.t,
      required this.color,
      required this.radius,
      this.single = false})
      : super(repaint: t);

  final Animation<double> t;
  final Color color;
  final double radius;

  /// A heartbeat: one ring, no second one half a period behind.
  final bool single;

  @override
  void paint(Canvas canvas, Size size) {
    final base = t.value;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..isAntiAlias = true;
    for (final shift in single ? const [0.0] : const [0.0, 0.5]) {
      final p = (base + shift) % 1.0;
      final grow = Curves.easeOut.transform(p) * DsMotion.pulseReach;
      final fade = math.pow(1 - p, 1.6).toDouble();
      stroke.color =
          color.withValues(alpha: color.a * DsMotion.pulseAlpha * fade);
      final r = RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(grow), Radius.circular(radius + grow));
      canvas.drawRRect(r, stroke);
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.t != t ||
      old.single != single;
}
