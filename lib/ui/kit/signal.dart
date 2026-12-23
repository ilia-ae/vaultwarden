// The risk grammar (DESIGN.md §3.2, §5.1–§5.4, §5.12): signal tiles, the
// Verify signal band, the pace strip, banners, chips and the timer.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../theme/ds.dart';
import 'motion.dart';

/// A filled rounded square with an outline glyph (§3.2). Sizes 28 · 32 ·
/// 36 · 48; glyph = size × 0.5, stroke 2.
class SignalTile extends StatelessWidget {
  const SignalTile(this.kind,
      {super.key, this.size = 36, this.glyph, this.glyphProgress = 1});

  final SignalKind kind;
  final double size;

  /// Overrides the kind's glyph (info banner: `info.circle` on neutral).
  final AppGlyph? glyph;

  /// The glyph drawn on, 0 → 1 (an outcome arriving, §13 A10).
  final double glyphProgress;

  @override
  Widget build(BuildContext context) {
    final t = Ds.of(context).tile(kind);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration:
            BoxDecoration(color: t.fill, borderRadius: DsRadius.tile(size)),
        child: Center(
          child: Glyph(glyph ?? kind.glyph,
              size: size * 0.5,
              color: t.glyph,
              strokeWidth: 2,
              progress: glyphProgress),
        ),
      ),
    );
  }
}

/// A neutral glyph tile for non-signal rows (PIN tools, 2FA methods):
/// `control` fill, `label` glyph 0.55 × size.
class GlyphTile extends StatelessWidget {
  const GlyphTile(this.glyph, {super.key, this.size = 36, this.radius});

  final AppGlyph glyph;
  final double size;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    final t = Ds.of(context).glyphTile;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
            color: t.fill, borderRadius: radius ?? DsRadius.tile(size)),
        child: Center(child: Glyph(glyph, size: size * 0.55, color: t.glyph)),
      ),
    );
  }
}

/// Formats a countdown as m:ss ("4:32", "0:48").
String formatClock(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The countdown ring: track `separator`, progress `label2` (caution under
/// 1:00), arc = time left / 5:00, clockwise from 12 o'clock (never mirrored).
class TimerRing extends StatelessWidget {
  const TimerRing({
    super.key,
    required this.left,
    this.total = const Duration(minutes: 5),
    this.size = 18,
    this.stroke = 2.5,
    this.color,
  });

  final Duration left;
  final Duration total;
  final double size;
  final double stroke;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    final urgent = left < const Duration(minutes: 1);
    final frac = total.inMilliseconds == 0
        ? 0.0
        : (left.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size.square(size),
        painter: _RingPainter(
          frac,
          track: c.separator,
          progress: color ?? (urgent ? c.caution : c.label2),
          stroke: stroke,
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.frac,
      {required this.track, required this.progress, required this.stroke});

  final double frac;
  final Color track, progress;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.width - stroke) / 2;
    final center = size.center(Offset.zero);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(center, r, p);
    if (frac <= 0) return;
    p
      ..color = progress
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: center, radius: r), -math.pi / 2,
        2 * math.pi * frac, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.frac != frac || old.track != track || old.progress != progress;
}

/// The countdown capsule (§5.4): 84×32 (compact 76×28, ring 16), ring at
/// left 10, digits at left 34. Laid out LTR in every locale.
class TimerCapsule extends StatelessWidget {
  const TimerCapsule({super.key, required this.left, this.compact = false});

  final Duration left;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final urgent = left < const Duration(minutes: 1);
    final h = compact ? DsSize.timerCompactH : DsSize.timerH;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        constraints: BoxConstraints(
            minWidth: compact ? DsSize.timerCompactW : DsSize.timerW,
            minHeight: h),
        padding: EdgeInsets.only(left: compact ? 8 : 10, right: 12),
        decoration: BoxDecoration(
          color: c.timerFill,
          borderRadius: DsRadius.capsule(h),
          border: c.timerEdge.a == 0 ? null : Border.all(color: c.timerEdge),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          TimerRing(left: left, size: compact ? 16 : 18),
          SizedBox(width: compact ? 6 : 6),
          // The digits roll as the seconds go (§13 A11).
          RollingText(formatClock(left),
              style: ds.text.monoTimer
                  .copyWith(color: urgent ? c.caution : c.label)),
        ]),
      ),
    );
  }
}

/// Ring 16 + digits, as used inside request rows (§5.10).
class TimerInline extends StatelessWidget {
  const TimerInline({super.key, required this.left});
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final urgent = left < const Duration(minutes: 1);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        TimerRing(left: left, size: 16, stroke: 2.2),
        const SizedBox(width: 6),
        Text(formatClock(left),
            style: ds.text.monoTimer
                .copyWith(color: urgent ? ds.colors.caution : ds.colors.label)),
      ]),
    );
  }
}

/// What the Verify head says (§5.1).
enum BandLevel {
  /// L0: page + hairline, neutral tile.
  seenBefore,

  /// L1: cautionWash, caution tile.
  newIp,

  /// L2: dangerWash, danger tile.
  deniedBefore,

  /// Outcome: successWash, approved tile.
  approved,

  /// Outcome: dangerWash, denied tile.
  denied,

  /// No longer pending / Expired: page + hairline, time tile.
  gone,
}

extension on BandLevel {
  SignalKind get tile => switch (this) {
        BandLevel.seenBefore => SignalKind.neutral,
        BandLevel.newIp => SignalKind.caution,
        BandLevel.deniedBefore => SignalKind.danger,
        BandLevel.approved => SignalKind.approved,
        BandLevel.denied => SignalKind.denied,
        BandLevel.gone => SignalKind.time,
      };

  bool get hairline => this == BandLevel.seenBefore || this == BandLevel.gone;
}

/// The signal band at the head of Verify (§5.1): full bleed, tile + level
/// word + reason, timer trailing; one VoiceOver element read first.
class SignalBand extends StatefulWidget {
  const SignalBand({
    super.key,
    required this.level,
    required this.word,
    required this.reason,
    this.left,
    required this.semanticLabel,
    this.compact = false,
    this.stand = false,
    this.padding = 16,
    this.settle = false,
    this.minHeight,
    this.card = false,
  });

  /// Drawn as the top of Verify's signal card (§13 A11): the levels without
  /// a wash fill with `ground` instead of `page`, and no hairline under it.
  final bool card;

  final BandLevel level;
  final String word;
  final String reason;

  /// Time left; null hides the capsule (outcomes, vanished, expired).
  final Duration? left;

  /// e.g. "Caution. New IP. First sign-in from this IP. 4 minutes 32
  /// seconds left."
  final String semanticLabel;

  /// Typing mode: 44 tall, tile 28 + level word only, compact capsule.
  final bool compact;

  /// Stand / Desk: 56 tall, tile 32.
  final bool stand;

  /// Content inset from the band's leading/trailing edges.
  final double padding;

  /// Play the "signal settle" once (L1/L2 on open, §3.8).
  final bool settle;

  /// Overrides the band's minimum height (82 for a reason in two lines,
  /// "No longer pending", B06).
  final double? minHeight;

  @override
  State<SignalBand> createState() => _SignalBandState();
}

class _SignalBandState extends State<SignalBand>
    with TickerProviderStateMixin {
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: DsMotion.signalSettle,
    value: 1,
  );

  /// Approved / Denied arriving on an open Verify (§13 A10): the wash
  /// floods in, the tile pops and its glyph is drawn on. Decorative: off
  /// under Reduce Motion (the band simply changes).
  late final AnimationController _outcome = AnimationController(
    vsync: this,
    duration: DsMotion.outcome,
    value: 1,
  );

  static bool _isOutcome(BandLevel l) =>
      l == BandLevel.approved || l == BandLevel.denied;

  @override
  void didUpdateWidget(SignalBand old) {
    super.didUpdateWidget(old);
    if (_isOutcome(widget.level) &&
        !_isOutcome(old.level) &&
        Motion.on(context)) {
      _outcome.forward(from: 0);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.settle) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        if (!reduce) _settle.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _settle.dispose();
    _outcome.dispose();
    super.dispose();
  }

  Color _fill(DsColors c) => switch (widget.level) {
        BandLevel.newIp => c.cautionWash,
        BandLevel.deniedBefore || BandLevel.denied => c.dangerWash,
        BandLevel.approved => c.successWash,
        BandLevel.seenBefore || BandLevel.gone => _base(c),
      };

  Color _base(DsColors c) => widget.card ? c.ground : c.page;

  Color _wordColor(DsColors c) => switch (widget.level) {
        BandLevel.newIp => c.caution,
        BandLevel.deniedBefore || BandLevel.denied => c.danger,
        BandLevel.approved => c.success,
        BandLevel.seenBefore || BandLevel.gone => c.label,
      };

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final washed = !widget.level.hairline;
    final tileSize = widget.compact ? 28.0 : (widget.stand ? 32.0 : 36.0);
    final minH = widget.minHeight ??
        (widget.compact
            ? DsSize.bandCompact
            : (widget.stand ? DsSize.bandStand : DsSize.band));
    final fill = _fill(c);
    final reasonColor = washed ? c.label : c.label2;

    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.word,
            style: ds.text.headline.copyWith(color: _wordColor(c))),
        if (!widget.compact && widget.reason.isNotEmpty)
          Text(widget.reason,
              style: ds.text.footnote.copyWith(color: reasonColor)),
      ],
    );

    final both = Listenable.merge([_settle, _outcome]);
    Widget band = AnimatedBuilder(
      animation: both,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_settle.value) *
            Curves.easeOut.transform(
                const Interval(0, 0.6).transform(_outcome.value));
        final bg =
            washed ? Color.lerp(_base(c), fill, 0.22 + 0.78 * t)! : fill;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            border: widget.level.hairline && !widget.card
                ? Border(bottom: BorderSide(color: c.separator, width: 0.5))
                : null,
          ),
          child: child,
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minH),
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
              horizontal: widget.padding,
              vertical: widget.compact || widget.stand ? 8 : 12),
          child: Row(children: [
            AnimatedBuilder(
              animation: both,
              builder: (context, _) {
                final o = _outcome.value;
                final pop = DsMotion.popFrom +
                    (1 - DsMotion.popFrom) *
                        DsMotion.overshoot
                            .transform(const Interval(0, 0.7).transform(o));
                return Transform.scale(
                  scale: (0.92 +
                          0.08 * Curves.easeOut.transform(_settle.value)) *
                      pop,
                  child: SignalTile(widget.level.tile,
                      size: tileSize,
                      glyphProgress: Curves.easeInOut
                          .transform(const Interval(0.25, 1).transform(o))),
                );
              },
            ),
            const SizedBox(width: 12),
            Expanded(child: text),
            if (widget.left != null) ...[
              const SizedBox(width: 8),
              TimerCapsule(left: widget.left!, compact: widget.compact),
            ],
          ]),
        ),
      ),
    );
    return Semantics(
      container: true,
      liveRegion: false,
      label: widget.semanticLabel,
      excludeSemantics: true,
      sortKey: const OrdinalSortKey(0),
      child: band,
    );
  }
}

/// The pace strip under the band (§5.2): cautionWash, stack glyph, one
/// footnote-600 line, no actions.
class PaceStrip extends StatelessWidget {
  const PaceStrip(this.text,
      {super.key, this.stand = false, this.padding = 16});

  final String text;
  final bool stand;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    // One element of its own, read right after the band (§5.8 order).
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      sortKey: const OrdinalSortKey(1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.cautionWash,
          border: Border(top: BorderSide(color: c.separator, width: 0.5)),
        ),
        child: ConstrainedBox(
          constraints:
              BoxConstraints(minHeight: stand ? DsSize.paceStand : DsSize.pace),
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
                horizontal: padding, vertical: 6),
            child: Row(children: [
              Glyph(AppGlyph.rectangleStack, size: 16, color: c.caution),
              const SizedBox(width: 8),
              Expanded(
                child: Text(text,
                    style: ds.text.footnoteStrong.copyWith(color: c.label)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Kinds of banner on ground (§5.3).
enum BannerKind { pace, account, info, caution, danger }

/// A banner box: tile 28, `subhead` 600 text (≤ 2 lines), optional
/// footnote, optional trailing inline button or text action.
class DsBanner extends StatelessWidget {
  const DsBanner({
    super.key,
    required this.kind,
    required this.text,
    this.detail,
    this.trailing,
  });

  final BannerKind kind;
  final String text;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final (fill, tile, glyph) = switch (kind) {
      BannerKind.pace => (c.cautionWash, SignalKind.pace, null),
      BannerKind.caution => (c.cautionWash, SignalKind.caution, null),
      BannerKind.account => (c.dangerWash, SignalKind.danger, null),
      BannerKind.danger => (c.dangerWash, SignalKind.danger, null),
      BannerKind.info => (c.page, SignalKind.neutral, AppGlyph.infoCircle),
    };
    return ClipRRect(
      borderRadius: DsRadius.boxAll,
      child: ColoredBox(
        color: fill,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
            child: Row(children: [
              SignalTile(tile, size: 28, glyph: glyph),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text,
                        maxLines: 3,
                        style: ds.text.subheadStrong.copyWith(color: c.label)),
                    if (detail != null)
                      Text(detail!,
                          style: ds.text.footnote.copyWith(color: c.label)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Chips (§5.12): 22 tall capsules for New IP, Denied before, Round-trip
/// OK; "Seen before" is plain label2 text.
enum ChipKind { newIp, deniedBefore, seenBefore, success }

class DsChip extends StatelessWidget {
  const DsChip(this.kind, this.text, {super.key});

  final ChipKind kind;
  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    if (kind == ChipKind.seenBefore) {
      return Text(text, style: ds.text.footnote.copyWith(color: c.label2));
    }
    final (fill, fg, glyph) = switch (kind) {
      ChipKind.newIp => (
          c.cautionWash,
          c.caution,
          AppGlyph.triangleExclamation
        ),
      ChipKind.deniedBefore => (c.dangerWash, c.danger, AppGlyph.octagonX),
      _ => (c.successWash, c.success, AppGlyph.circleCheck),
    };
    return Container(
      constraints: const BoxConstraints(minHeight: DsSize.chip),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: fill, borderRadius: DsRadius.capsule(DsSize.chip)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Glyph(glyph, size: 12, color: fg, strokeWidth: 2),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ds.text.footnoteStrong.copyWith(color: fg, height: 1)),
        ),
      ]),
    );
  }
}

/// Marks a status for screen readers as one phrase (glyph + word).
class StatusSemantics extends StatelessWidget {
  const StatusSemantics({super.key, required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Semantics(label: label, excludeSemantics: true, child: child);
}
