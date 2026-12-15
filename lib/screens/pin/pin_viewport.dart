import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../glass.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/keyboard_dismiss.dart';

/// Below this much height for content (the window minus the status bar, the
/// top bar and the home indicator) the PIN tools use their dense layout.
///
/// Decided by the space, never by the device: the iPhone Duo's outer display
/// (466 × 678 pt: 605 pt under the title-only top bar with the side rail,
/// 503 pt under the full top bar), an iPhone SE (547 pt) and phones in
/// landscape are dense; an iPhone 17 (663 pt) and taller keep the roomy
/// layout. Measured without the keyboard, so opening it never switches.
const double kPinDenseMaxHeight = 640;

/// How much room the PIN tools have, set by the PIN section for its single
/// column ([PinViewportHost]); the two-pane tiers have none (each pane
/// scrolls on its own and keeps the result in view).
///
/// * [dense]: a short viewport ([kPinDenseMaxHeight]): tighter cards, help
///   paragraphs behind ⓘ, so a tool's steps fit on one screen.
/// * [typing]: a field of the section has focus and the software keyboard
///   is up: helper lines under the fields fold away.
/// * [stickyHost]: a [PinStickyResult] may pin a compact copy of its result
///   above the keyboard (or the bottom edge) while the full one is out of
///   view.
@immutable
class PinViewport extends InheritedWidget {
  const PinViewport({
    super.key,
    required this.dense,
    required this.typing,
    required this.stickyHost,
    required this.stripBottom,
    required this.stripInsets,
    required this.visibleBottom,
    this.stripShown,
    required super.child,
  });

  final bool dense;
  final bool typing;
  final bool stickyHost;

  /// Distance of the sticky strip from the bottom of the section: clear of
  /// the home indicator; with the keyboard up, just above it, beside the
  /// Done pill (or above the pill when there is no room beside it).
  final double stripBottom;

  /// Left and right distance of the strip from the section's edges: in line
  /// with the cards, and clear of the Done pill when it sits beside it.
  final EdgeInsets stripInsets;

  /// How far above the section's bottom edge content counts as visible:
  /// the home indicator, or the row of the keyboard's Done pill.
  final double visibleBottom;

  /// Set by the [PinStickyResult] whose strip is on screen: the host then
  /// fades the column out above the strip, so nothing shows behind it.
  final ValueNotifier<bool>? stripShown;

  /// Height the sticky strip takes at text scale 1.0, its gap included.
  static const double stripExtent = 84;

  /// The part of [stripExtent] that is the gap above the strip.
  static const double stripGap = 4;

  /// The strip follows the text size up to this factor: it is a compact
  /// copy (one line of cells, scaled down to fit), the result card itself
  /// keeps every size.
  static const double stripMaxTextScale = 1.35;

  /// The strip's text scale factor at [context] (clamped).
  static double stripScaleOf(BuildContext context) => math.min(
      MediaQuery.textScalerOf(context).scale(10) / 10, stripMaxTextScale);

  static const PinViewport _none = PinViewport(
    dense: false,
    typing: false,
    stickyHost: false,
    stripBottom: 0,
    stripInsets: EdgeInsets.zero,
    visibleBottom: 0,
    child: SizedBox.shrink(),
  );

  static PinViewport? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PinViewport>();

  /// The nearest viewport; outside the section's single column (two-pane
  /// tiers, a tool pumped on its own) nothing is dense or sticky.
  static PinViewport of(BuildContext context) => maybeOf(context) ?? _none;

  /// Whether the dense layout applies at [context].
  static bool denseOf(BuildContext context) => of(context).dense;

  /// Whether the user is typing in the section ([typing]).
  static bool typingOf(BuildContext context) => of(context).typing;

  /// Height of the sticky strip with its gap at the current text scale;
  /// 0 where there is none.
  static double stickyReserveOf(BuildContext context) {
    final v = of(context);
    if (!v.stickyHost) return 0;
    return stripExtent * stripScaleOf(context);
  }

  /// Room a field keeps between itself and the keyboard when the keyboard
  /// scrolls it into view: the sticky strip may sit there.
  static double fieldClearanceOf(BuildContext context) {
    final v = of(context);
    if (!v.stickyHost) return 0;
    return v.stripBottom + stickyReserveOf(context);
  }

  @override
  bool updateShouldNotify(PinViewport oldWidget) =>
      dense != oldWidget.dense ||
      typing != oldWidget.typing ||
      stickyHost != oldWidget.stickyHost ||
      stripBottom != oldWidget.stripBottom ||
      stripInsets != oldWidget.stripInsets ||
      visibleBottom != oldWidget.visibleBottom ||
      stripShown != oldWidget.stripShown;
}

/// Installs the [PinViewport] of the PIN section's single column and the
/// local [Overlay] its sticky result strip lives in.
///
/// Put it inside the section's `KeyboardDismissRegion` (its box ends at the
/// keyboard's top edge) and around the scroll view, so the strip sits above
/// the keyboard and under the privacy cover.
class PinViewportHost extends StatefulWidget {
  const PinViewportHost({
    super.key,
    required this.width,
    required this.gutters,
    required this.child,
  });

  /// The section's width.
  final double width;

  /// Left and right distance of the cards from the section's edges (safe
  /// area, centred column and the cards' own margin).
  final EdgeInsets gutters;
  final Widget child;

  /// Narrower than this beside the Done pill, the strip goes above it.
  static const double minStripWidth = 220;

  /// Whether the section's single column at [size] with these insets is
  /// dense ([kPinDenseMaxHeight]). [padding] is the section's own (its top
  /// includes the top bar); [viewPadding] keeps the home indicator while the
  /// keyboard is up.
  static bool isDense(Size size, EdgeInsets padding, EdgeInsets viewPadding) =>
      size.height - padding.top - viewPadding.bottom < kPinDenseMaxHeight;

  @override
  State<PinViewportHost> createState() => _PinViewportHostState();
}

class _PinViewportHostState extends State<PinViewportHost>
    with WidgetsBindingObserver {
  /// Has focus while a field inside the host does (no element lookups:
  /// during a tier change a focused field can be mid-move).
  final _scope = FocusNode(
    debugLabel: 'PinViewportHost',
    canRequestFocus: false,
    skipTraversal: true,
  );
  bool _typing = false;
  bool _donePill = false;
  final _stripShown = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    _stripShown.addListener(_onStrip);
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_update);
    // A field may already have focus (the tools move between layouts).
    WidgetsBinding.instance.addPostFrameCallback((_) => _update());
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_update);
    WidgetsBinding.instance.removeObserver(this);
    _scope.dispose();
    _stripShown.dispose();
    super.dispose();
  }

  /// Usually notified after layout (post-frame); from a strip that goes
  /// away with its tool, during the frame: then on the next one.
  void _onStrip() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    } else {
      setState(() {});
    }
  }

  @override
  void didChangeMetrics() => _update();

  /// Reads the keyboard and the focus; true when something changed.
  bool _read() {
    // The Scaffold strips the keyboard inset from its body: read the view.
    final keyboardUp = View.of(context).viewInsets.bottom > 0;
    final typing = keyboardUp && _scope.hasFocus;
    // The same rule as the KeyboardDismissRegion's Done pill.
    final focus = typing ? FocusManager.instance.primaryFocus?.context : null;
    final done = focus != null &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        keyboardLacksReturnKey(
            focus.findAncestorWidgetOfExactType<EditableText>()?.keyboardType);
    final changed = typing != _typing || done != _donePill;
    _typing = typing;
    _donePill = done;
    return changed;
  }

  /// Called outside the build (focus and metrics notifications).
  void _update() {
    if (!mounted) return;
    if (_read()) setState(() {});
  }

  /// Width of the keyboard's Done pill (KeyboardDismissRegion): its label
  /// with 18 pt on each side, at least 72 pt.
  double _donePillWidth(BuildContext context) {
    final theme = Theme.of(context);
    final painter = TextPainter(
      text: TextSpan(
        text: AppLocalizations.of(context)!.keyboardDone,
        style:
            theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return math.max(72, width + 36);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final dense =
        PinViewportHost.isDense(media.size, media.padding, media.viewPadding);
    var insets = widget.gutters;
    double stripBottom;
    double visibleBottom;
    if (_donePill) {
      // The Done pill floats 8 pt above the keyboard at the trailing edge
      // (12 pt in from the safe area). The strip shares its row, in line
      // with the cards on the leading side; without the room for that, it
      // sits above the pill.
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final pillSide = (rtl ? media.padding.left : media.padding.right) +
          12 +
          _donePillWidth(context) +
          8;
      final beside = rtl
          ? insets.copyWith(left: math.max(insets.left, pillSide))
          : insets.copyWith(right: math.max(insets.right, pillSide));
      if (widget.width - beside.horizontal >=
          PinViewportHost.minStripWidth * PinViewport.stripScaleOf(context)) {
        insets = beside;
        stripBottom = 8;
      } else {
        stripBottom = KeyboardDismissRegion.reservedHeight;
      }
      visibleBottom = KeyboardDismissRegion.reservedHeight - 8;
    } else if (_typing) {
      // Right above a keyboard with a return key (its top is this box's
      // bottom edge; the home indicator is under the keyboard).
      stripBottom = 8;
      visibleBottom = 0;
    } else {
      stripBottom = media.padding.bottom + 8;
      visibleBottom = media.padding.bottom;
    }
    return PinViewport(
      dense: dense,
      typing: _typing,
      stickyHost: true,
      stripBottom: stripBottom,
      stripInsets: insets,
      visibleBottom: visibleBottom,
      stripShown: _stripShown,
      child: Focus(
        focusNode: _scope,
        includeSemantics: false,
        // Clip.none: the overlay adds nothing to what the column paints.
        child: Overlay.wrap(
          clipBehavior: Clip.none,
          // While the strip is up, the column ends in a short fade right
          // above it: no half-hidden card or button peeks out behind it
          // (the strip lives in the overlay, above this entry).
          child: _BottomFade(
            hidden: _stripShown.value
                ? stripBottom +
                    PinViewport.stripExtent *
                        PinViewport.stripScaleOf(context) -
                    PinViewport.stripGap
                : null,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The output row of a PIN tool's result. While the section is dense or
/// the user is typing, and this row is not entirely in view (scrolled away,
/// or under the keyboard), a compact copy ([strip]) is pinned at the bottom
/// of the visible area: above the keyboard and its Done pill, in line with
/// the cards. A tap on it scrolls the full result into view.
///
/// Outside a [PinViewport.stickyHost] (two-pane tiers, where the result has
/// a pane of its own) this is just [child].
class PinStickyResult extends StatefulWidget {
  const PinStickyResult({
    super.key,
    required this.child,
    required this.strip,
  });

  /// The full output row (its rect decides whether the strip is needed).
  final Widget child;

  /// The compact copy ([PinResultStrip]); null = nothing worth pinning yet.
  final Widget? strip;

  /// Semantics identifier of the strip while it is shown.
  static const String stripId = 'pin_result_strip';

  @override
  State<PinStickyResult> createState() => _PinStickyResultState();
}

class _PinStickyResultState extends State<PinStickyResult>
    with WidgetsBindingObserver {
  final _portal = OverlayPortalController();
  ScrollPosition? _position;

  bool _checkScheduled = false;

  /// This row's strip is the one on screen ([PinViewport.stripShown]).
  ValueNotifier<bool>? _shownIn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_schedule);
      _position = position?..addListener(_schedule);
    }
  }

  @override
  void dispose() {
    // Children are unmounted before their ancestors: the host's notifier
    // is still alive here.
    _shownIn?.value = false;
    _position?.removeListener(_schedule);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() => _schedule();

  bool get _eligible {
    final v = PinViewport.of(context);
    return v.stickyHost && widget.strip != null && (v.dense || v.typing);
  }

  /// Checks after the next layout, once per frame.
  void _schedule() {
    if (_checkScheduled || !mounted) return;
    _checkScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _checkScheduled = false;
      _check();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _check() {
    if (!mounted) return;
    final eligible = _eligible;
    var away = false;
    if (eligible) {
      final box = context.findRenderObject() as RenderBox?;
      final overlay =
          Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize && overlay != null && overlay.hasSize) {
        final top = box.localToGlobal(Offset.zero, ancestor: overlay).dy;
        final bottom = top + box.size.height;
        final padding = MediaQuery.paddingOf(context);
        final visibleTop = padding.top;
        final v = PinViewport.of(context);
        // Once shown, the strip stays until the row is clear of it.
        final visibleBottom = _portal.isShowing
            ? overlay.size.height -
                v.stripBottom -
                PinViewport.stickyReserveOf(context) +
                PinViewport.stripGap
            : overlay.size.height - v.visibleBottom;
        away = top < visibleTop - 0.5 || bottom > visibleBottom + 0.5;
      }
    }
    // Shown only while the output row is not entirely in view.
    final show = eligible && away;
    if (show != _portal.isShowing) {
      show ? _portal.show() : _portal.hide();
    }
    final notifier = PinViewport.of(context).stripShown;
    if (show) {
      if (_shownIn != notifier) _shownIn?.value = false;
      _shownIn = notifier;
      notifier?.value = true;
    } else if (_shownIn != null) {
      _shownIn!.value = false;
      _shownIn = null;
    }
  }

  void _reveal() {
    final instant = MediaQuery.disableAnimationsOf(context);
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: instant ? Duration.zero : const Duration(milliseconds: 450),
      curve: appSpring,
    );
  }

  @override
  Widget build(BuildContext context) {
    _schedule();
    final strip = widget.strip;
    if (!PinViewport.of(context).stickyHost) return widget.child;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final v = PinViewport.of(context);
        return Positioned(
          left: v.stripInsets.left,
          right: v.stripInsets.right,
          bottom: v.stripBottom,
          child: _StripFrame(
            onTap: _reveal,
            child: strip ?? const SizedBox.shrink(),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Slides and fades the strip in and out with the app's spring (at once
/// under Reduce Motion); hidden, it takes no taps and says nothing.
class _StripFrame extends StatelessWidget {
  const _StripFrame({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    final strip = Semantics(
      identifier: PinStickyResult.stripId,
      container: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        child: child,
      ),
    );
    if (instant) return strip;
    // Rises into place with the app's spring when it appears; it goes at
    // once, as the full result comes into view.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: appSpring,
      child: strip,
      builder: (context, t, child) => FractionalTranslation(
        translation: Offset(0, 0.3 * (1 - t)),
        child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      ),
    );
  }
}

/// Paints its child faded out over its bottom [hidden] pt (a 20 pt fade
/// above them); with [hidden] null, just the child.
class _BottomFade extends SingleChildRenderObjectWidget {
  const _BottomFade({required this.hidden, required super.child});

  final double? hidden;

  @override
  _RenderBottomFade createRenderObject(BuildContext context) =>
      _RenderBottomFade(hidden);

  @override
  void updateRenderObject(
          BuildContext context, _RenderBottomFade renderObject) =>
      renderObject.hidden = hidden;
}

class _RenderBottomFade extends RenderProxyBox {
  _RenderBottomFade(this._hidden);

  static const double _fade = 20;

  double? _hidden;
  set hidden(double? value) {
    if (value == _hidden) return;
    final wasOn = _hidden != null;
    _hidden = value;
    if (wasOn != (value != null)) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _hidden != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final hidden = _hidden;
    if (child == null || hidden == null || size.height <= 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final h = size.height;
    final end = ((h - hidden) / h).clamp(0.0, 1.0);
    final start = ((h - hidden - _fade) / h).clamp(0.0, end);
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [
        Color(0xFFFFFFFF),
        Color(0xFFFFFFFF),
        Color(0x00FFFFFF),
        Color(0x00FFFFFF),
      ],
      stops: [0, start, end, 1],
    ).createShader(Offset.zero & size);
    final mask = (layer as ShaderMaskLayer?) ?? ShaderMaskLayer();
    mask
      ..shader = shader
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    layer = mask;
    context.pushLayer(mask, super.paint, offset);
  }
}

/// The strip's card: the look of the tools' [ContentCard], fully opaque
/// (content scrolls under it) and lifted by a shadow.
class _StripSurface extends StatelessWidget {
  const _StripSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 10),
      decoration: ShapeDecoration(
        color: dark ? const Color(0xFF1C1D26) : Colors.white,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(
            width: 0.5,
            color: dark
                ? Colors.white.withValues(alpha: contrast ? 0.40 : 0.14)
                : Colors.black.withValues(alpha: contrast ? 0.35 : 0.08),
          ),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// The compact result the sticky strip shows: a caption over [child] (the
/// result's cells, or a short status), on an opaque card like the tools'.
class PinResultStrip extends StatelessWidget {
  const PinResultStrip({
    super.key,
    required this.label,
    required this.child,
    this.semanticsLabel,
  });

  final String label;
  final Widget child;

  /// What a screen reader hears (by default [label] only: the cells are
  /// described by the full result's own label rules).
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: semanticsLabel ?? label,
      child: ExcludeSemantics(
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: PinViewport.stripMaxTextScale,
          child: _StripSurface(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                // Always one line: scaled down rather than wrapped, so the
                // strip's height is known ([PinViewport.stripExtent]).
                FittedBox(fit: BoxFit.scaleDown, child: child),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
