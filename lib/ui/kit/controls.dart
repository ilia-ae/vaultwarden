// Controls of the design (DESIGN.md §5.16–§5.18, §13 A3): buttons, glass
// circles, the segmented control, the switch, text and secure fields, the
// long secure (seed) field and code boxes. Strings come in as parameters;
// every visual value comes from the tokens (lib/theme/).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../theme/ds.dart';
import '../../theme/ds_overlays.dart';
import 'surface.dart';

/// One node for a control, with its Semantics [identifier] (Maestro /
/// XCUITest id) on that node rather than on an empty container above it
/// (see lib/widgets/control_id.dart).
Widget _controlNode(String? identifier, Widget child) => MergeSemantics(
      child: identifier == null
          ? child
          : Semantics(identifier: identifier, child: child),
    );

/// `appSpring` (§3.8: response 0.40 s, damping 0.80) as a [Curve] over
/// [_springTime].
class _DsSpring extends Curve {
  const _DsSpring();

  static final SpringSimulation _sim = SpringSimulation(DsMotion.spring, 0, 1, 0);

  @override
  double transformInternal(double t) => _sim.x(t * _springTime.inMilliseconds / 1000);
}

const Duration _springTime = Duration(milliseconds: 400);
const Curve _spring = _DsSpring();

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

// ---------------------------------------------------------------------------
// Buttons (§5.18)
// ---------------------------------------------------------------------------

/// The kinds of §5.18.
enum DsButtonKind {
  /// `approve` fill, white `headline` (+ glyph 20). Only in the Verify dock.
  approve,

  /// Looks like [approve]: the one primary of a Setup / Lock / Storage-error
  /// step (R1). At most 340 wide on panes ≥ 400 ([DsButton.primaryMaxWidth]).
  primary,

  /// `control` fill, `headline` `label` (Deny, Cancel, Back to requests).
  neutral,

  /// 36 capsule, padding 14, `subhead` 600, optional glyph 17 (Show, Copy,
  /// Deny all). Laid out 44 tall with the capsule centred (44 hit).
  inline,

  /// No fill, `tint` `subhead` (or `headline` when large). Laid out at
  /// least 44×44 (44 hit).
  text,
}

/// A button of §5.18: 50 capsules (approve / primary / neutral), the 36
/// inline capsule and text buttons. Pressed: scale 0.97 + the pressed fill.
///
/// Disabled ([onPressed] null): approve / primary become the dock's
/// "locked" look (`control` fill, `label2`, no glyph); the others fade to
/// 40 %. [busy] swaps the glyph for a 20 spinner, shows [busyLabel] and
/// ignores taps (e.g. "Approving…").
class DsButton extends StatelessWidget {
  const DsButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = DsButtonKind.neutral,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.destructive = false,
    this.onBanner = false,
    this.large = false,
    this.expand,
    this.maxWidth,
    this.height,
    this.semanticLabel,
    this.semanticsIdentifier,
  });

  /// The Verify dock's Approve (glyph `touchid` on the Duo, `faceid` on the
  /// iPhone).
  const DsButton.approve({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.expand,
    this.maxWidth,
    this.semanticLabel,
    this.semanticsIdentifier,
  })  : kind = DsButtonKind.approve,
        destructive = false,
        onBanner = false,
        large = false,
        height = null;

  /// The one primary of a Setup / Lock step (Continue, Sign in, Unlock).
  const DsButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.expand,
    this.maxWidth,
    this.semanticLabel,
    this.semanticsIdentifier,
  })  : kind = DsButtonKind.primary,
        destructive = false,
        onBanner = false,
        large = false,
        height = null;

  /// A 50 `control` capsule (Deny, Cancel, Done, Back to requests).
  const DsButton.neutral({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.destructive = false,
    this.expand,
    this.maxWidth,
    this.height,
    this.semanticLabel,
    this.semanticsIdentifier,
  })  : kind = DsButtonKind.neutral,
        onBanner = false,
        large = false;

  /// A 36 inline capsule (Show, Hide, Copy, Deny all).
  const DsButton.inline({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.destructive = false,
    this.onBanner = false,
    this.semanticLabel,
    this.semanticsIdentifier,
  })  : kind = DsButtonKind.inline,
        large = false,
        expand = false,
        maxWidth = null,
        height = null;

  /// A text button (Check now, Log out, Secure ›).
  const DsButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.busy = false,
    this.busyLabel,
    this.destructive = false,
    this.large = false,
    this.semanticLabel,
    this.semanticsIdentifier,
  })  : kind = DsButtonKind.text,
        onBanner = false,
        expand = false,
        maxWidth = null,
        height = null;

  /// The widest a primary gets on panes ≥ 400 (§5.18).
  static const double primaryMaxWidth = 340;

  final String label;
  final VoidCallback? onPressed;
  final DsButtonKind kind;

  /// Leading glyph: 20 on 50 capsules (8 gap), 17 on inline and text (6).
  final AppGlyph? glyph;
  final bool busy;

  /// The label while [busy] ("Approving…"); null keeps [label].
  final String? busyLabel;

  /// `danger` text. On neutral and inline capsules the fill becomes `page`
  /// (R14: danger never sits on `control`), with a 1 px `separator` edge
  /// unless [onBanner].
  final bool destructive;

  /// Inline buttons inside banners: `page` fill (§5.3).
  final bool onBanner;

  /// Text buttons: `headline` instead of `subhead`.
  final bool large;

  /// 50-tall kinds fill the width they are given (default); false hugs
  /// the label. Inline and text buttons always hug.
  final bool? expand;

  /// Caps the width (e.g. [primaryMaxWidth]); the button centres itself.
  final double? maxWidth;

  /// Overrides the capsule height (alerts use 48).
  final double? height;

  /// Replaces the label for VoiceOver.
  final String? semanticLabel;
  final String? semanticsIdentifier;

  bool get _tall =>
      kind == DsButtonKind.approve ||
      kind == DsButtonKind.primary ||
      kind == DsButtonKind.neutral;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final enabled = onPressed != null;
    final filledKind =
        kind == DsButtonKind.approve || kind == DsButtonKind.primary;
    // The dock's "locked" Approve: control fill, label2, no glyph.
    final locked = filledKind && !enabled && !busy;

    Color? fill;
    Color? pressed;
    Color? edge;
    Color fg;
    switch (kind) {
      case DsButtonKind.approve:
      case DsButtonKind.primary:
        fill = locked ? c.control : c.approve;
        pressed = c.approvePressed;
        fg = locked ? c.label2 : c.onApprove;
      case DsButtonKind.neutral:
      case DsButtonKind.inline:
        final pageFill =
            destructive || (kind == DsButtonKind.inline && onBanner);
        fill = pageFill ? c.page : c.control;
        pressed = c.controlPressed;
        edge = destructive && !onBanner ? c.separator : null;
        fg = destructive ? c.danger : c.label;
      case DsButtonKind.text:
        fg = destructive ? c.danger : c.tint;
    }

    final inline = kind == DsButtonKind.inline;
    final text = kind == DsButtonKind.text;
    final h = height ??
        (inline ? DsSize.inlineButton : (text ? null : DsSize.button));
    final glyphSize = _tall ? 20.0 : 17.0;
    final gap = _tall ? DsSize.s8 : 6.0;
    final baseStyle = switch (kind) {
      DsButtonKind.inline => ds.text.subheadStrong,
      DsButtonKind.text => large ? ds.text.headline : ds.text.subhead,
      _ => ds.text.headline,
    };
    final style = baseStyle.copyWith(color: fg);
    final shown = busy ? (busyLabel ?? label) : label;

    Widget? lead;
    if (busy) {
      lead = DsSpinner(size: glyphSize, color: fg);
    } else if (glyph != null && !locked) {
      lead = Glyph(glyph!, size: glyphSize, color: fg);
    }

    Widget content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (lead != null) ...[lead, SizedBox(width: gap)],
        Flexible(
          child: Text(shown, style: style, textAlign: TextAlign.center),
        ),
      ],
    );

    if (h != null) {
      content = ConstrainedBox(
        constraints: BoxConstraints(minHeight: h),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: inline ? 14 : DsSize.s20, vertical: DsSize.s4),
          child: Align(widthFactor: 1, heightFactor: 1, child: content),
        ),
      );
      content = Align(widthFactor: 1, heightFactor: 1, child: content);
    }
    final radius = h == null ? null : DsRadius.capsule(h);
    if (edge != null) {
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
            borderRadius: radius, border: Border.all(color: edge)),
        child: content,
      );
    }

    final expands = _tall && (expand ?? true);
    if (expands) content = SizedBox(width: double.infinity, child: content);

    Widget button = Pressable(
      onTap: busy ? null : onPressed,
      enabled: !busy,
      color: fill,
      pressedColor: pressed,
      borderRadius: radius,
      semanticLabel: semanticLabel,
      excludeChildSemantics: semanticLabel != null,
      child: content,
    );
    if (!enabled && !busy && !filledKind) {
      button = Opacity(opacity: Ds.disabledOpacity, child: button);
    }
    if (!_tall) button = _MinTarget(child: button);
    if (maxWidth != null) {
      button = Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth!),
          child: button,
        ),
      );
    }
    return _controlNode(semanticsIdentifier, button);
  }
}

/// The activity spinner (iOS look: eight spokes fading round), e.g. 20 in
/// a busy button, 14 in the status header. Decorative: say what is busy in
/// the text next to it.
class DsSpinner extends StatefulWidget {
  const DsSpinner({super.key, this.size = 20, this.color});

  final double size;

  /// Defaults to `label2`.
  final Color? color;

  @override
  State<DsSpinner> createState() => _DsSpinnerState();
}

class _DsSpinnerState extends State<DsSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1000))
    ..repeat();

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Ds.of(context).colors.label2;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(painter: _SpinnerPainter(_turn, color)),
      ),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.turn, this.color) : super(repaint: turn);

  final Animation<double> turn;
  final Color color;
  static const int _spokes = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final head = (turn.value * _spokes).floor();
    final p = Paint()
      ..strokeWidth = r * 0.22
      ..strokeCap = StrokeCap.round;
    canvas.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < _spokes; i++) {
      final age = (head - i) % _spokes; // 0 = brightest
      p.color = color.withValues(alpha: _fade(age));
      final a = 2 * math.pi * i / _spokes - math.pi / 2;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(d * (r * 0.45), d * (r * 0.9), p);
    }
  }

  static double _fade(int age) => 1 - age * 0.7 / _spokes;

  @override
  bool shouldRepaint(_SpinnerPainter old) =>
      old.color != color || old.turn != turn;
}

/// A glass circle (§5.18): 44 (40 in the Stand top bar) with a `label`
/// glyph 17–20 (Back, More, Close, Wipe). A 40 circle is laid out 44×44,
/// centred, so its hit area is 44.
class GlassCircle extends StatelessWidget {
  const GlassCircle({
    super.key,
    required this.glyph,
    required this.semanticLabel,
    required this.onPressed,
    this.size = DsSize.glassCircle,
    this.glyphSize = 17,
    this.semanticsIdentifier,
  });

  final AppGlyph glyph;

  /// Required: the circle has no visible text.
  final String semanticLabel;
  final VoidCallback? onPressed;

  /// [DsSize.glassCircle] (44) or [DsSize.glassCircleStand] (40).
  final double size;
  final double glyphSize;
  final String? semanticsIdentifier;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    Widget circle = SizedBox.square(
      dimension: size,
      child: Glass(
        borderRadius: DsRadius.capsule(size),
        child: Center(child: Glyph(glyph, size: glyphSize, color: c.label)),
      ),
    );
    if (onPressed == null) {
      circle = Opacity(opacity: Ds.disabledOpacity, child: circle);
    }
    return _controlNode(
      semanticsIdentifier,
      _MinTarget(
        child: Pressable(
          onTap: onPressed,
          semanticLabel: semanticLabel,
          excludeChildSemantics: true,
          child: circle,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Segmented control (§5.17) and switch (§5.16)
// ---------------------------------------------------------------------------

/// Lays a control drawn smaller than 44 out in at least 44×44 with the
/// visual centred (§13 A3), and passes every touch inside that 44 to the
/// control at the nearest point of its visual. (A hit area wider than the
/// layout is lost as soon as a box of the control's own size — its own
/// Semantics node, a tight Row — checks its bounds first.)
class _MinTarget extends StatelessWidget {
  const _MinTarget({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints:
            const BoxConstraints(minWidth: DsSize.hit, minHeight: DsSize.hit),
        child: Align(widthFactor: 1, heightFactor: 1, child: _ClampHit(child: child)),
      );
}

/// Accepts touches up to 44×44 around its child and hands them to the
/// child clamped inside it.
class _ClampHit extends SingleChildRenderObjectWidget {
  const _ClampHit({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderClampHit();
}

class _RenderClampHit extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final dx = ((DsSize.hit - size.width) / 2).clamp(0.0, double.infinity);
    final dy = ((DsSize.hit - size.height) / 2).clamp(0.0, double.infinity);
    final area = Rect.fromLTRB(-dx, -dy, size.width + dx, size.height + dy);
    if (!area.contains(position)) return false;
    final inside = Offset(
      position.dx.clamp(0.0, size.width - 0.01),
      position.dy.clamp(0.0, size.height - 0.01),
    );
    if (hitTestChildren(result, position: inside)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

/// One option of a [DsSegmented].
@immutable
class DsSegment<T> {
  const DsSegment(this.value, this.label, {this.semanticsIdentifier});

  final T value;
  final String label;
  final String? semanticsIdentifier;
}

/// The segmented control (§5.17, R13: 2–4 short options inside content):
/// 32 tall `control` capsule track, a `page` thumb inset 2 with a soft
/// shadow, `footnote` 600 labels (`label` selected, `label2` others), equal
/// segments. The thumb springs to the selection (no motion under Reduce
/// Motion); a selection haptic on change. Each segment is a selectable
/// button. Fills the width it is given.
///
/// Laid out 44 tall (§13 A3): the 32 track sits centred with 6 above and
/// below, and the segments answer over the whole 44. AX text grows it.
class DsSegmented<T> extends StatelessWidget {
  const DsSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.semanticLabel,
  }) : assert(segments.length >= 2 && segments.length <= 4);

  /// Space above and below the 32 track inside the 44 layout.
  static const double margin = (DsSize.hit - DsSize.segmented) / 2;
  static const double _inset = 2;

  final List<DsSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  /// Names the group for VoiceOver ("Filter").
  final String? semanticLabel;

  /// The width of the widest word of [label] in [style] at the current text
  /// size.
  static double widestWord(
      BuildContext context, String label, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final word in label.split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  /// The narrowest control that shows every label of [labels] on one line
  /// at the current text size, without scaling.
  static double widthFor(BuildContext context, List<String> labels) {
    final style = Ds.of(context).text.footnoteStrong;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return labels.length * (widest + 2 * DsSize.s4) + 2 * _inset;
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final reduce = _reduceMotion(context);
    final index = segments.indexWhere((s) => s.value == selected);
    final n = segments.length;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: semanticLabel,
      child: LayoutBuilder(builder: (context, box) {
        final segW = (box.maxWidth - 2 * _inset) / n;
        return Stack(children: [
          Positioned.fill(
            top: margin,
            bottom: margin,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.control,
                borderRadius: DsRadius.capsule(DsSize.segmented),
              ),
            ),
          ),
          if (index >= 0)
            AnimatedPositionedDirectional(
              duration: reduce ? Duration.zero : _springTime,
              curve: _spring,
              start: _inset + index * segW,
              width: segW,
              top: margin + _inset,
              bottom: margin + _inset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.page,
                  borderRadius:
                      DsRadius.capsule(DsSize.segmented - 2 * _inset),
                  boxShadow: ds.segmentedThumbShadow,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _inset),
            child: Row(children: [
              for (var i = 0; i < n; i++)
                Expanded(child: _segment(ds, i, i == index)),
            ]),
          ),
        ]);
      }),
    );
  }

  Widget _segment(Ds ds, int i, bool isSelected) {
    final s = segments[i];
    final change = onChanged;
    final style = ds.text.footnoteStrong
        .copyWith(color: isSelected ? ds.colors.label : ds.colors.label2);
    return _controlNode(
      s.semanticsIdentifier,
      Semantics(
        selected: isSelected,
        inMutuallyExclusiveGroup: true,
        child: Pressable(
          onTap: change == null
              ? null
              : () {
                  if (isSelected) return;
                  HapticFeedback.selectionClick();
                  change(s.value);
                },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DsSize.hit),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: DsSize.s4, vertical: margin + DsSize.s4),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                // At large text the label wraps between words and the
                // control grows with it (the track and thumb follow the
                // row's height); a word wider than the segment ("Декодировать"
                // in 82 pt) is scaled down whole, never broken; nothing is cut.
                child: LayoutBuilder(builder: (context, box) {
                  final text = Text(s.label,
                      style: style, textAlign: TextAlign.center);
                  if (!box.maxWidth.isFinite ||
                      widestWord(context, s.label, style) <= box.maxWidth) {
                    return text;
                  }
                  return FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(s.label,
                        style: style,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        softWrap: false),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The platform switch of the Switch row (§5.16, R13: inside rows only):
/// 51×31 track `switchOn` / `control`, white 27 thumb with a shadow; the
/// thumb's side also shows the state (mirrored in RTL). Tap or drag.
/// Laid out 51×44 with the track centred (the whole 44 answers).
class DsSwitch extends StatefulWidget {
  const DsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
    this.semanticsIdentifier,
  });

  static const double width = 51, height = 31, thumb = 27;

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Usually the row's label ("Touch ID for every approval").
  final String? semanticLabel;
  final String? semanticsIdentifier;

  @override
  State<DsSwitch> createState() => _DsSwitchState();
}

class _DsSwitchState extends State<DsSwitch> {
  double _drag = 0;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final reduce = _reduceMotion(context);
    final value = widget.value;
    final change = widget.onChanged;
    final duration = reduce ? Duration.zero : _springTime;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    const width = DsSwitch.width, height = DsSwitch.height;
    const thumb = DsSwitch.thumb;

    Widget track = AnimatedContainer(
      duration: duration,
      curve: Curves.easeOut,
      width: width,
      height: height,
      padding: const EdgeInsets.all((height - thumb) / 2),
      decoration: BoxDecoration(
        color: value ? c.switchOn : c.control,
        borderRadius: DsRadius.capsule(height),
      ),
      child: AnimatedAlign(
        duration: duration,
        curve: _spring,
        alignment: value
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Container(
          width: thumb,
          height: thumb,
          decoration: BoxDecoration(
            color: c.switchThumb,
            shape: BoxShape.circle,
            boxShadow: ds.switchThumbShadow,
          ),
        ),
      ),
    );
    if (change == null) {
      track = Opacity(opacity: Ds.disabledOpacity, child: track);
    }

    return _controlNode(
      widget.semanticsIdentifier,
      Semantics(
        toggled: value,
        enabled: change != null,
        label: widget.semanticLabel,
        onTap: change == null ? null : () => change(!value),
        child: SizedBox(
          width: width,
          height: DsSize.hit,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: change == null ? null : () => change(!value),
            onHorizontalDragStart: change == null ? null : (_) => _drag = 0,
            onHorizontalDragUpdate:
                change == null ? null : (d) => _drag += d.delta.dx,
            onHorizontalDragEnd: change == null
                ? null
                : (_) {
                    if (_drag.abs() < 4) return;
                    final on = rtl ? _drag < 0 : _drag > 0;
                    if (on != widget.value) change(on);
                  },
            child: Center(child: track),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Fields (§5.17, §5.6)
// ---------------------------------------------------------------------------

/// The text a [DsField] holds.
enum DsFieldText {
  /// `body` (names, emails, passwords).
  body,

  /// `monoData` 15 500 (URLs, serials).
  data,

  /// `monoTyped` 17 500 (the typed phrase word).
  typed,
}

TextStyle _fieldStyle(Ds ds, DsFieldText text) => switch (text) {
      DsFieldText.body => ds.text.body,
      DsFieldText.data => ds.text.monoData,
      DsFieldText.typed => ds.text.monoTyped,
    }
        .copyWith(color: ds.colors.label);

/// The error line under a field (§5.17): `octagon.x` 14 + `footnote`
/// `danger`, 6 below; announced when it appears.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        liveRegion: true,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Glyph(AppGlyph.octagonX, size: 14, color: ds.colors.danger),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                style: ds.text.footnote.copyWith(color: ds.colors.danger)),
          ),
        ]),
      ),
    );
  }
}

/// The 48 / r 12 box of a field: fill `field` on ground or `control` on
/// page; focus = 2 px `tint` inner ring; error = 1 px `danger` border.
BoxDecoration _fieldEdge(Ds ds, {required bool focused, required bool error}) =>
    BoxDecoration(
      borderRadius: DsRadius.wellAll,
      border: error
          ? Border.all(color: ds.colors.danger)
          : focused
              ? Border.all(color: ds.colors.tint, width: Ds.focusRing)
              : null,
    );

/// Owns a [FocusNode] when the caller gives none and rebuilds on focus.
mixin _FocusTracking<W extends StatefulWidget> on State<W> {
  FocusNode? _own;
  FocusNode? get _given;
  FocusNode get focus => _given ?? (_own ??= FocusNode());

  @override
  void initState() {
    super.initState();
    focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (mounted) setState(() {});
  }

  void _swapFocus(FocusNode? old) {
    final before = old ?? _own;
    if (before == focus) return;
    before?.removeListener(_onFocus);
    focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    focus.removeListener(_onFocus);
    _own?.dispose();
    super.dispose();
  }
}

/// A text field (§5.17): 48 tall, r 12, `field` on ground / `control` on
/// page ([onPage]), `body` text (or mono, [text]), placeholder `label2`.
/// Focus = 2 px `tint` inner ring; [error] = 1 px `danger` border and a
/// `footnote` line 6 below with `octagon.x` 14. URLs and emails: pass
/// `textDirection: TextDirection.ltr`.
class DsField extends StatefulWidget {
  const DsField({
    super.key,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.onPage = false,
    this.error,
    this.text = DsFieldText.body,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.textDirection,
    this.autofocus = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.obscureText = false,
    this.trailing,
    this.semanticLabel,
    this.semanticsIdentifier,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;

  /// On `page` (Verify, sheets): `control` fill; on ground: `field`.
  final bool onPage;

  /// Shown under the field; null = no error.
  final String? error;
  final DsFieldText text;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final TextDirection? textDirection;
  final bool autofocus;
  final bool autocorrect;
  final bool enableSuggestions;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;

  /// Dots instead of the text (use [DsSecureField]).
  final bool obscureText;

  /// At the trailing edge inside the field (e.g. `circle.check` 20
  /// `success` on a matching typed word, or the eye toggle).
  final Widget? trailing;

  /// The field's name for VoiceOver (the section header above it).
  final String? semanticLabel;
  final String? semanticsIdentifier;

  @override
  State<DsField> createState() => _DsFieldState();
}

class _DsFieldState extends State<DsField> with _FocusTracking<DsField> {
  @override
  FocusNode? get _given => widget.focusNode;

  @override
  void didUpdateWidget(DsField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) _swapFocus(old.focusNode);
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final w = widget;
    final obscure = w.obscureText;
    final field = TextField(
      controller: w.controller,
      focusNode: focus,
      enabled: w.enabled,
      autofocus: w.autofocus,
      style: _fieldStyle(ds, w.text),
      textDirection: w.textDirection,
      keyboardType: w.keyboardType,
      textInputAction: w.textInputAction,
      autofillHints: w.enabled ? w.autofillHints : null,
      onSubmitted: w.onSubmitted,
      onChanged: w.onChanged,
      obscureText: obscure,
      obscuringCharacter: '•',
      autocorrect: obscure ? false : w.autocorrect,
      enableSuggestions: obscure ? false : w.enableSuggestions,
      textCapitalization: w.textCapitalization,
      inputFormatters: w.inputFormatters,
      cursorColor: c.tint,
      keyboardAppearance: ds.brightness,
      decoration: InputDecoration.collapsed(
        hintText: w.placeholder,
        hintStyle: ds.text.body.copyWith(color: c.label2),
      ),
    );
    final box = Container(
      constraints: const BoxConstraints(minHeight: DsSize.field),
      padding: EdgeInsetsDirectional.only(
          start: DsSize.s16,
          end: w.trailing == null ? DsSize.s16 : 2,
          top: DsSize.s4,
          bottom: DsSize.s4),
      decoration: BoxDecoration(
        color: w.onPage ? c.control : c.field,
        borderRadius: DsRadius.wellAll,
      ),
      foregroundDecoration:
          _fieldEdge(ds, focused: focus.hasFocus, error: w.error != null),
      child: Row(children: [
        Expanded(
          child: _controlNode(
            w.semanticsIdentifier,
            Semantics(label: w.semanticLabel, child: field),
          ),
        ),
        if (w.trailing != null) w.trailing!,
      ]),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Opacity(opacity: w.enabled ? 1 : Ds.disabledOpacity, child: box),
        if (w.error != null) _ErrorLine(w.error!),
      ],
    );
  }
}

/// The eye toggle of the secure fields: `eye` / `eye.slash` 20 `label2`
/// in a 44 hit area.
class _EyeToggle extends StatelessWidget {
  const _EyeToggle({
    required this.revealed,
    required this.onToggle,
    required this.showLabel,
    required this.hideLabel,
  });

  final bool revealed;
  final VoidCallback? onToggle;
  final String showLabel, hideLabel;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    return Pressable(
      onTap: onToggle,
      semanticLabel: revealed ? hideLabel : showLabel,
      excludeChildSemantics: true,
      child: SizedBox.square(
        dimension: DsSize.hit,
        child: Center(
          child: Glyph(revealed ? AppGlyph.eyeSlash : AppGlyph.eye,
              size: 20, color: c.label2),
        ),
      ),
    );
  }
}

/// A secure field (§5.17): dots, a trailing `eye` 20 toggle in a 44 hit
/// area ([showLabel] / [hideLabel] for VoiceOver). Never prefill it.
class DsSecureField extends StatefulWidget {
  const DsSecureField({
    super.key,
    required this.showLabel,
    required this.hideLabel,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.onPage = false,
    this.error,
    this.textInputAction,
    this.autofillHints = const [AutofillHints.password],
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.semanticLabel,
    this.semanticsIdentifier,
  });

  /// "Show password" / "Hide password".
  final String showLabel, hideLabel;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final bool onPage;
  final String? error;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final bool autofocus;
  final String? semanticLabel;
  final String? semanticsIdentifier;

  @override
  State<DsSecureField> createState() => _DsSecureFieldState();
}

class _DsSecureFieldState extends State<DsSecureField> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return DsField(
      controller: w.controller,
      focusNode: w.focusNode,
      placeholder: w.placeholder,
      onPage: w.onPage,
      error: w.error,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: w.textInputAction,
      autofillHints: w.autofillHints,
      onSubmitted: w.onSubmitted,
      onChanged: w.onChanged,
      enabled: w.enabled,
      autofocus: w.autofocus,
      autocorrect: false,
      enableSuggestions: false,
      obscureText: !_revealed,
      semanticLabel: w.semanticLabel,
      semanticsIdentifier: w.semanticsIdentifier,
      trailing: _EyeToggle(
        revealed: _revealed,
        showLabel: w.showLabel,
        hideLabel: w.hideLabel,
        onToggle:
            w.enabled ? () => setState(() => _revealed = !_revealed) : null,
      ),
    );
  }
}

/// The long secure field for a seed phrase (§5.17): at least 96 tall,
/// several lines. Hidden, it shows one dot group "•••••" per word
/// (`monoData` `label2`, two spaces apart) and keeps the words out of
/// VoiceOver; the `eye` toggle reveals them. Seed words are LTR.
class DsLongSecureField extends StatefulWidget {
  const DsLongSecureField({
    super.key,
    required this.showLabel,
    required this.hideLabel,
    this.controller,
    this.focusNode,
    this.placeholder,
    this.onPage = false,
    this.error,
    this.textInputAction = TextInputAction.done,
    this.onSubmitted,
    this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.textDirection = TextDirection.ltr,
    this.semanticLabel,
    this.semanticsIdentifier,
  });

  static const double minHeight = 96;

  final String showLabel, hideLabel;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? placeholder;
  final bool onPage;
  final String? error;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final bool autofocus;
  final TextDirection textDirection;
  final String? semanticLabel;
  final String? semanticsIdentifier;

  /// The mask for [text]: one "•••••" group per word.
  static String mask(String text) {
    final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return List.filled(words.length, '•••••').join('  ');
  }

  @override
  State<DsLongSecureField> createState() => _DsLongSecureFieldState();
}

class _DsLongSecureFieldState extends State<DsLongSecureField>
    with _FocusTracking<DsLongSecureField> {
  TextEditingController? _ownText;
  bool _revealed = false;

  @override
  FocusNode? get _given => widget.focusNode;

  TextEditingController get _text =>
      widget.controller ?? (_ownText ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    _text.addListener(_onText);
  }

  @override
  void didUpdateWidget(DsLongSecureField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) _swapFocus(old.focusNode);
    if (old.controller != widget.controller) {
      (old.controller ?? _ownText)?.removeListener(_onText);
      _text.addListener(_onText);
    }
  }

  void _onText() {
    if (mounted && !_revealed) setState(() {});
  }

  @override
  void dispose() {
    _text.removeListener(_onText);
    _ownText?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final w = widget;
    final hidden = !_revealed;
    final style = ds.text.monoData.copyWith(color: c.label);
    final mask = DsLongSecureField.mask(_text.text);
    // Flutter cannot obscure several lines: hidden, the field is one
    // obscured line with clear ink under the dot groups, so its value
    // stays out of VoiceOver; revealed, it is a normal multi-line field.
    final field = TextField(
      controller: _text,
      focusNode: focus,
      enabled: w.enabled,
      autofocus: w.autofocus,
      obscureText: hidden,
      obscuringCharacter: '•',
      maxLines: hidden ? 1 : null,
      minLines: hidden ? null : 3,
      style: hidden ? style.copyWith(color: Colors.transparent) : style,
      cursorColor: hidden ? Colors.transparent : c.tint,
      textDirection: w.textDirection,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: w.textInputAction,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: w.onSubmitted,
      onChanged: w.onChanged,
      keyboardAppearance: ds.brightness,
      decoration: InputDecoration.collapsed(
        hintText: w.placeholder,
        hintStyle: ds.text.body.copyWith(color: c.label2),
      ),
    );
    final box = GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: w.enabled ? focus.requestFocus : null,
      child: Container(
        constraints:
            const BoxConstraints(minHeight: DsLongSecureField.minHeight),
        padding: const EdgeInsetsDirectional.only(
            start: DsSize.s16, end: 2, top: DsSize.s12, bottom: DsSize.s12),
        decoration: BoxDecoration(
          color: w.onPage ? c.control : c.field,
          borderRadius: DsRadius.wellAll,
        ),
        foregroundDecoration:
            _fieldEdge(ds, focused: focus.hasFocus, error: w.error != null),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              // The mask is a second unpositioned child: the box grows
              // with it (24 words ≈ 6 lines), and the field keeps its
              // place in the tree (and its focus) when the mask appears.
              child: Stack(
                alignment: AlignmentDirectional.topStart,
                children: [
                  _controlNode(
                    w.semanticsIdentifier,
                    Semantics(label: w.semanticLabel, child: field),
                  ),
                  if (hidden && mask.isNotEmpty)
                    IgnorePointer(
                      child: ExcludeSemantics(
                        child: Text(mask,
                            textDirection: w.textDirection,
                            style: style.copyWith(color: c.label2)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -DsSize.s8),
            child: _EyeToggle(
              revealed: _revealed,
              showLabel: w.showLabel,
              hideLabel: w.hideLabel,
              onToggle: w.enabled
                  ? () => setState(() => _revealed = !_revealed)
                  : null,
            ),
          ),
        ]),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Opacity(opacity: w.enabled ? 1 : Ds.disabledOpacity, child: box),
        if (w.error != null) _ErrorLine(w.error!),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Code boxes (§5.17)
// ---------------------------------------------------------------------------

/// Code boxes (§5.17): [length] boxes 48×56, gap 8, an extra 8 between the
/// two halves (6 → 336 wide), `monoCode` 28 digits; the box being typed
/// gets a 2 px `tint` ring and a caret. One hidden field underneath (number
/// pad, one-time-code autofill) is the single VoiceOver element.
class DsCodeBoxes extends StatefulWidget {
  const DsCodeBoxes({
    super.key,
    this.controller,
    this.focusNode,
    this.length = 6,
    this.onCompleted,
    this.onChanged,
    this.onPage = false,
    this.error,
    this.enabled = true,
    this.autofocus = false,
    this.semanticLabel,
    this.semanticsIdentifier,
  }) : assert(length > 0);

  static const double boxWidth = 48, boxHeight = 56;

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final int length;

  /// Called once each time the last digit is typed.
  final ValueChanged<String>? onCompleted;
  final ValueChanged<String>? onChanged;
  final bool onPage;
  final String? error;
  final bool enabled;
  final bool autofocus;

  /// "6-digit code".
  final String? semanticLabel;
  final String? semanticsIdentifier;

  /// The total width for [length] boxes (336 for 6).
  static double widthFor(int length) =>
      length * boxWidth +
      (length - 1) * DsSize.s8 +
      (length > 1 ? DsSize.s8 : 0);

  @override
  State<DsCodeBoxes> createState() => _DsCodeBoxesState();
}

class _DsCodeBoxesState extends State<DsCodeBoxes>
    with _FocusTracking<DsCodeBoxes> {
  TextEditingController? _ownText;
  String _last = '';

  @override
  FocusNode? get _given => widget.focusNode;

  TextEditingController get _text =>
      widget.controller ?? (_ownText ??= TextEditingController());

  @override
  void initState() {
    super.initState();
    _last = _text.text;
    _text.addListener(_onText);
  }

  @override
  void didUpdateWidget(DsCodeBoxes old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) _swapFocus(old.focusNode);
    if (old.controller != widget.controller) {
      (old.controller ?? _ownText)?.removeListener(_onText);
      _text.addListener(_onText);
      _last = _text.text;
    }
  }

  void _onText() {
    final now = _text.text;
    if (now == _last) {
      if (mounted) setState(() {});
      return;
    }
    _last = now;
    if (mounted) setState(() {});
    widget.onChanged?.call(now);
    if (now.length == widget.length) widget.onCompleted?.call(now);
  }

  @override
  void dispose() {
    _text.removeListener(_onText);
    _ownText?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final w = widget;
    final typed = _text.text;
    final focused = focus.hasFocus;
    final active = focused ? typed.length.clamp(0, w.length - 1) : -1;
    final digit = ds.text.monoCode.copyWith(color: c.label);
    final half = (w.length / 2).ceil();

    Widget box(int i) {
      final ch = i < typed.length ? typed[i] : '';
      final isActive = i == active;
      return Container(
        width: DsCodeBoxes.boxWidth,
        height: DsCodeBoxes.boxHeight,
        decoration: BoxDecoration(
          color: w.onPage ? c.control : c.field,
          borderRadius: DsRadius.wellAll,
        ),
        foregroundDecoration:
            _fieldEdge(ds, focused: isActive, error: w.error != null),
        alignment: Alignment.center,
        child: ch.isNotEmpty
            ? Text(ch, style: digit, textDirection: TextDirection.ltr)
            : isActive
                ? SizedBox(
                    width: Ds.focusRing,
                    height: digit.fontSize,
                    child: ColoredBox(color: c.tint),
                  )
                : null,
      );
    }

    final boxes = Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: [
        for (var i = 0; i < w.length; i++) ...[
          if (i > 0) SizedBox(width: i == half ? 2 * DsSize.s8 : DsSize.s8),
          box(i),
        ],
      ],
    );

    final field = TextField(
      controller: _text,
      focusNode: focus,
      enabled: w.enabled,
      autofocus: w.autofocus,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(w.length),
      ],
      textInputAction: TextInputAction.done,
      showCursor: false,
      enableSuggestions: false,
      autocorrect: false,
      cursorColor: Colors.transparent,
      style: digit.copyWith(color: Colors.transparent),
      textDirection: TextDirection.ltr,
      keyboardAppearance: ds.brightness,
      decoration: const InputDecoration.collapsed(hintText: null),
    );

    // Digits are 28 pt already; the boxes keep their size at AX text
    // sizes and shrink to fit a narrow pane.
    final body = MediaQuery.withNoTextScaling(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Stack(children: [
          ExcludeSemantics(child: boxes),
          Positioned.fill(
            child: TextSelectionTheme(
              data: const TextSelectionThemeData(
                selectionColor: Colors.transparent,
                selectionHandleColor: Colors.transparent,
              ),
              child: _controlNode(
                w.semanticsIdentifier,
                Semantics(label: w.semanticLabel, child: field),
              ),
            ),
          ),
        ]),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Opacity(opacity: w.enabled ? 1 : Ds.disabledOpacity, child: body),
        if (w.error != null) _ErrorLine(w.error!),
      ],
    );
  }
}
