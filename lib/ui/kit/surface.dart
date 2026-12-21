// Base surfaces of the design (DESIGN.md §3.3, §3.7, §5.15): glass for
// controls only, opaque boxes and ruled rows for content, the press scale.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/ds.dart';

/// Scales its child to 0.97 while pressed (§5.18). Not a button by itself:
/// wrap the visual of a control that already handles taps.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.enabled = true,
    this.pressedColor,
    this.color,
    this.borderRadius,
    this.semanticLabel,
    this.button = true,
    this.excludeChildSemantics = false,
    this.minSize = const Size(DsSize.hit, DsSize.hit),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  /// Fill while pressed (`controlPressed` / `approvePressed`); null keeps
  /// [color].
  final Color? pressedColor;
  final Color? color;
  final BorderRadius? borderRadius;
  final String? semanticLabel;
  final bool button;
  final bool excludeChildSemantics;

  /// The hit area grows to at least this size around the visual (§13 A3).
  final Size minSize;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.enabled && widget.onTap != null;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    Widget visual = widget.child;
    final fill = _down && live ? (widget.pressedColor ?? widget.color) : widget.color;
    if (fill != null) {
      visual = DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: widget.borderRadius),
        child: visual,
      );
    }
    visual = AnimatedScale(
      scale: _down && live ? 0.97 : 1,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 90),
      child: visual,
    );
    return Semantics(
      button: widget.button,
      enabled: live,
      label: widget.semanticLabel,
      excludeSemantics: widget.excludeChildSemantics,
      onTap: live ? widget.onTap : null,
      child: _MinHit(
        minSize: widget.minSize,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: live ? (_) => _set(true) : null,
          onTapUp: live ? (_) => _set(false) : null,
          onTapCancel: () => _set(false),
          onTap: live ? widget.onTap : null,
          child: visual,
        ),
      ),
    );
  }
}

/// Gives a small visual a hit area of at least [minSize] (§13 A3): the box
/// takes max(child, minSize) in layout with the visual centred, and a touch
/// anywhere in it reaches the visual (like Material's input padding). A
/// visual already that big is laid out unchanged.
class _MinHit extends SingleChildRenderObjectWidget {
  const _MinHit({required this.minSize, super.child});
  final Size minSize;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMinHit(minSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMinHit renderObject) {
    renderObject.minSize = minSize;
  }
}

class _RenderMinHit extends RenderShiftedBox {
  _RenderMinHit(this._minSize) : super(null);

  Size _minSize;
  set minSize(Size v) {
    if (v == _minSize) return;
    _minSize = v;
    markNeedsLayout();
  }

  Size _grow(Size child, BoxConstraints c) => c.constrain(Size(
        child.width < _minSize.width ? _minSize.width : child.width,
        child.height < _minSize.height ? _minSize.height : child.height,
      ));

  @override
  double computeMinIntrinsicWidth(double height) =>
      (child?.getMinIntrinsicWidth(height) ?? 0) < _minSize.width
          ? _minSize.width
          : child!.getMinIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) =>
      (child?.getMinIntrinsicHeight(width) ?? 0) < _minSize.height
          ? _minSize.height
          : child!.getMinIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      (child?.getMaxIntrinsicWidth(height) ?? 0) < _minSize.width
          ? _minSize.width
          : child!.getMaxIntrinsicWidth(height);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      (child?.getMaxIntrinsicHeight(width) ?? 0) < _minSize.height
          ? _minSize.height
          : child!.getMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.constrain(_minSize);
    return _grow(c.getDryLayout(constraints.loosen()), constraints);
  }

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.constrain(_minSize);
      return;
    }
    // Tight constraints (e.g. Expanded) pass through unchanged.
    c.layout(constraints.isTight ? constraints : constraints.loosen(),
        parentUsesSize: true);
    size = _grow(c.size, constraints);
    final data = c.parentData! as BoxParentData;
    data.offset = Alignment.center.alongOffset(size - c.size as Offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final c = child;
    if (c == null) return false;
    // Anywhere in the grown box counts as the visual's centre.
    final data = c.parentData! as BoxParentData;
    final local = position - data.offset;
    final inside = (Offset.zero & c.size).contains(local)
        ? position
        : data.offset + c.size.center(Offset.zero);
    return result.addWithPaintOffset(
      offset: data.offset,
      position: inside,
      hitTest: (BoxHitTestResult r, Offset p) {
        if (c.hitTest(r, position: p)) {
          r.add(BoxHitTestEntry(this, position));
          return true;
        }
        return false;
      },
    );
  }
}

/// Glass of §3.3 for controls (strip capsules, tab bars, nav circles,
/// menus): blur + saturation, fill, 1 pt edge, shadow and top highlight.
/// Reduce Transparency (and Increase Contrast) make it solid `page` with a
/// `separator` edge.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    required this.borderRadius,
    this.shadow = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool shadow;

  /// Solid under Increase Contrast or Reduce Transparency (§3.3).
  static bool solidAt(BuildContext context) =>
      (MediaQuery.maybeHighContrastOf(context) ?? false) ||
      ReduceTransparency.of(context);

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final g = ds.glass;
    final solid = solidAt(context);
    final decoration = BoxDecoration(
      color: solid ? g.solidFill : g.fill,
      borderRadius: borderRadius,
      border: Border.all(color: solid ? g.solidEdge : g.edge),
      boxShadow: shadow && !solid ? g.shadow : null,
    );
    Widget body = DecoratedBox(
      decoration: decoration,
      child: solid
          ? child
          : DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [g.highlight, g.highlight.withValues(alpha: 0)],
                  stops: const [0, 0.04],
                ),
              ),
              child: child,
            ),
    );
    if (solid) return body;
    return ClipRRect(
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: BackdropFilter(
        filter: ui.ImageFilter.compose(
          outer: ui.ColorFilter.matrix(_saturate(DsGlass.saturation)),
          inner: ui.ImageFilter.blur(
              sigmaX: DsGlass.blurSigma, sigmaY: DsGlass.blurSigma),
        ),
        child: body,
      ),
    );
  }

  static List<double> _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return [
      r * i + s, g * i, b * i, 0, 0, //
      r * i, g * i + s, b * i, 0, 0, //
      r * i, g * i, b * i + s, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }
}

/// Whether the system asks for less transparency. Fed by the platform
/// bridge where available (iOS: UIAccessibility.isReduceTransparencyEnabled
/// in the Duo report); defaults to false.
class ReduceTransparency extends InheritedWidget {
  const ReduceTransparency({super.key, required this.enabled, required super.child});
  final bool enabled;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReduceTransparency>()?.enabled ??
      false;

  @override
  bool updateShouldNotify(ReduceTransparency old) => old.enabled != enabled;
}

/// A box (inset group) on ground: `page` fill, radius 16, rows separated by
/// hairlines inset to the row text (§5.15). On page, use [RuledRows].
class InsetBox extends StatelessWidget {
  const InsetBox({super.key, required this.children, this.dividerIndent = 16});

  final List<Widget> children;

  /// Where the hairline between rows starts (the row text's left edge).
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    return ClipRRect(
      borderRadius: DsRadius.boxAll,
      child: ColoredBox(
        color: c.page,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _ruled(children, c.separator, dividerIndent),
        ),
      ),
    );
  }
}

/// Ruled rows on page: no fill, hairlines across the content width.
class RuledRows extends StatelessWidget {
  const RuledRows({super.key, required this.children, this.dividerIndent = 0});

  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _ruled(children, c.separator, dividerIndent),
    );
  }
}

List<Widget> _ruled(List<Widget> rows, Color line, double indent) => [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) Hairline(color: line, indent: indent),
        rows[i],
      ],
    ];

/// A 1-physical-pixel line (the hairline of §3.1 `separator`).
class Hairline extends StatelessWidget {
  const Hairline({super.key, this.color, this.indent = 0, this.vertical = false});

  final Color? color;
  final double indent;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Ds.of(context).colors.separator;
    final px = 1 / (MediaQuery.maybeDevicePixelRatioOf(context) ?? 3);
    final line = vertical
        ? SizedBox(width: px, child: ColoredBox(color: c))
        : SizedBox(height: px, child: ColoredBox(color: c));
    if (indent == 0 || vertical) return line;
    return Padding(padding: EdgeInsetsDirectional.only(start: indent), child: line);
  }
}

/// A section header (`caps`, label2) 8 above its box, inset 16 (§5.14).
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing, this.inset = 16});

  final String text;
  final Widget? trailing;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: inset, end: inset, bottom: 8),
      child: Semantics(
        header: true,
        child: Row(children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: ds.text.caps.copyWith(color: ds.colors.label2)),
          ),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// A section footer (`footnote`, label2) 8 below its box, inset 16.
class SectionFooter extends StatelessWidget {
  const SectionFooter(this.text, {super.key, this.leading, this.inset = 16});

  final String text;
  final Widget? leading;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: inset, end: inset, top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Expanded(
          child: Text(text,
              style: ds.text.footnote.copyWith(color: ds.colors.label2)),
        ),
      ]),
    );
  }
}

/// The scroll-edge effect (§3.3): a 32 pt fade from [background] at 0 % to
/// 90 % — the only gradient allowed. [up] fades towards the top.
class ScrollEdge extends StatelessWidget {
  const ScrollEdge({super.key, required this.background, this.up = false, this.height = 32});

  final Color background;
  final bool up;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final end = ds.scrollEdge(background);
    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: up ? Alignment.bottomCenter : Alignment.topCenter,
              end: up ? Alignment.topCenter : Alignment.bottomCenter,
              colors: [background.withValues(alpha: 0), end],
            ),
          ),
        ),
      ),
    );
  }
}
