// Overlays (DESIGN.md §5.19, R7, R8): medium / large sheets, action sheets,
// alerts and menus. One at a time; on the unfolded Duo each opens in one
// half — pass `anchorPoint` (a point in the half it belongs to; the app
// reports the fold as a DisplayFeature, see lib/services/duo_geometry.dart).
// Without one, Stand / Desk use the bottom half (the decide zone).
// Dismissing (swipe down, scrim tap, Cancel) always returns null / false:
// the safe choice.
import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/ds.dart';
import '../../theme/ds_overlays.dart';
import '../frame.dart';
import 'controls.dart';
import 'nav.dart' show StripItem;
import 'surface.dart';

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// A row that highlights while pressed (no press scale: rows do not
/// shrink). One VoiceOver button.
class _HighlightRow extends StatefulWidget {
  const _HighlightRow({
    required this.onTap,
    required this.color,
    required this.pressedColor,
    required this.minHeight,
    required this.child,
    this.selected,
    this.identifier,
  });

  final VoidCallback onTap;
  final Color? color;
  final Color pressedColor;
  final double minHeight;
  final Widget child;
  final bool? selected;
  final String? identifier;

  @override
  State<_HighlightRow> createState() => _HighlightRowState();
}

class _HighlightRowState extends State<_HighlightRow> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final row = Semantics(
      button: true,
      selected: widget.selected,
      identifier: widget.identifier,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: ColoredBox(
          color: (_down ? widget.pressedColor : widget.color) ??
              Colors.transparent,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: widget.minHeight),
            child: widget.child,
          ),
        ),
      ),
    );
    return MergeSemantics(child: row);
  }
}

// ---------------------------------------------------------------------------
// Where a sheet sits on the Duo
// ---------------------------------------------------------------------------

/// R8 on Stand / Desk: an overlay opened without an anchor opens in
/// the bottom half (the decide zone, where the finger is), not in
/// Flutter's fallback sub-screen (the top one). Elsewhere [anchorPoint]
/// as given: null keeps Flutter's choice.
Offset? _anchorOrDefault(BuildContext context, Offset? anchorPoint) {
  if (anchorPoint != null) return anchorPoint;
  final g = FrameGeometry.fromContext(context);
  return g.frame.isStacked ? g.right?.center : null;
}

/// R8: the anchor for an overlay opened from the widget at [context]. On
/// the spread, the centre of that widget, so the overlay opens on the
/// page that holds its trigger (a switch on the right page, Log out on
/// the left one), whatever the text direction. Elsewhere null: Stand /
/// Desk open it in the bottom half ([_anchorOrDefault]); the other frames
/// have one area.
Offset? dsTriggerAnchor(BuildContext context) {
  if (FrameGeometry.fromContext(context).frame != UiFrame.spread) return null;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// R8 on Stand / Desk: what a sheet docked in one half keeps free so it
/// ends at the fold band's edge. The system splits the window at the fold
/// it reports; the band the app keeps clear is wider (Desk y 443–507).
/// Top half (an [anchor] above the fold): extra room below; bottom half
/// (the default, [_anchorOrDefault]): a lower ceiling.
({double bottom, double top}) _foldRoom(BuildContext context, Offset? anchor) {
  final g = FrameGeometry.fromContext(context);
  final band = g.fold;
  final seam = g.layout.seam;
  if (!g.frame.isStacked || band == null || seam == null) {
    return (bottom: 0, top: 0);
  }
  final upper = anchor == null || anchor.dy < seam.center.dy;
  return upper
      ? (bottom: (seam.top - band.top).clamp(0.0, double.infinity), top: 0)
      : (
          bottom: 0,
          top: (band.bottom - seam.bottom).clamp(0.0, double.infinity)
        );
}

/// Applies [_foldRoom] around a sheet's content.
Widget _keepOffFold(({double bottom, double top}) room, Widget child) {
  if (room.bottom == 0 && room.top == 0) return child;
  return LayoutBuilder(
    builder: (context, box) => ConstrainedBox(
      constraints: BoxConstraints(
          maxHeight: box.maxHeight.isFinite
              ? (box.maxHeight - room.top - room.bottom)
                  .clamp(0.0, double.infinity)
              : double.infinity),
      child: Padding(
        padding: EdgeInsets.only(bottom: room.bottom),
        child: child,
      ),
    ),
  );
}

/// B39: while a sheet is up on the Duo cover, the strip's top lane offers
/// Close (the sheet's safe choice), above the scrim.
class _CoverStripClose extends StatefulWidget {
  const _CoverStripClose({required this.geometry, required this.child});

  final FrameGeometry geometry;
  final Widget child;

  @override
  State<_CoverStripClose> createState() => _CoverStripCloseState();
}

class _CoverStripCloseState extends State<_CoverStripClose> {
  final _portal = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    _portal.show();
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.geometry;
    final strip = g.strip;
    if (g.frame != UiFrame.cover || strip == null) return widget.child;
    final label = AppLocalizations.of(context)?.stripClose ??
        MaterialLocalizations.of(context).closeButtonLabel;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (overlayContext) => Positioned(
        left: strip.left,
        width: strip.width,
        top: g.stripTop,
        child: Center(
          child: StripItem(
            glyph: AppGlyph.xmark,
            label: label,
            identifier: 'btn_sheet_close',
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ),
      ),
      child: widget.child,
    );
  }
}

// ---------------------------------------------------------------------------
// Sheets
// ---------------------------------------------------------------------------

/// Shows a sheet (§5.19): `page` fill, top corners r 28, full width of its
/// half / area, a grabber 36×5 (`label2` 40 %) at top + 6, content padding
/// 20 (plus the home-indicator area and the keyboard), `scrim` behind.
/// Swipe down or a scrim tap closes it with null — the safe choice.
///
/// Medium (default) is the iOS medium detent: at least half the height
/// it may take (B07 470–874 on the iPhone, B39 290–678 on the cover),
/// taller when the content needs it, scrolling when even the whole height
/// is not enough; [large] fills the area up to 8 below the top safe area ("Secure your
/// account") and gives [builder] the whole height (use Expanded / Spacer).
/// [anchorPoint] picks the half of the unfolded Duo (R8); without one it
/// is the bottom half on Stand / Desk. [dismissLabel] makes the grabber a
/// VoiceOver button that closes the sheet.
Future<T?> showDsSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool large = false,
  Offset? anchorPoint,
  EdgeInsetsGeometry padding = DsSheetFrame.contentPadding,
  String? dismissLabel,
  bool isDismissible = true,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
}) {
  final ds = Ds.of(context);
  final geometry = FrameGeometry.fromContext(context);
  final anchor = _anchorOrDefault(context, anchorPoint);
  final room = _foldRoom(context, anchor);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: ds.colors.page,
    barrierColor: ds.colors.scrim,
    barrierLabel: dismissLabel,
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: DsRadius.sheetTop),
    clipBehavior: Clip.antiAlias,
    constraints: const BoxConstraints(),
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    enableDrag: isDismissible,
    showDragHandle: false,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchor,
    sheetAnimationStyle:
        _reduceMotion(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => _CoverStripClose(
      geometry: geometry,
      child: _keepOffFold(
        room,
        DsSheetFrame(
          large: large,
          padding: padding,
          dismissLabel: isDismissible ? dismissLabel : null,
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// The inside of a [showDsSheet] sheet: grabber, padding, scrolling.
/// Public for previews and tests; use [showDsSheet].
class DsSheetFrame extends StatelessWidget {
  const DsSheetFrame({
    super.key,
    required this.child,
    this.large = false,
    this.padding = contentPadding,
    this.dismissLabel,
  });

  /// §5.19 content padding 20 (measured below the grabber).
  static const EdgeInsetsGeometry contentPadding =
      EdgeInsetsDirectional.all(DsSize.s20);

  /// Grabber: 36×5 at top + 6.
  static const double grabberWidth = 36, grabberHeight = 5, grabberTop = 6;

  /// The large detent stops this far below the top safe area.
  static const double largeTopGap = DsSize.s8;

  /// The medium detent takes at least this share of the height a sheet
  /// may take (iOS `.medium`: half).
  static const double mediumMinShare = 0.5;

  final Widget child;
  final bool large;
  final EdgeInsetsGeometry padding;
  final String? dismissLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final mq = MediaQuery.of(context);
    final pad = padding
        .add(EdgeInsets.only(bottom: mq.padding.bottom + mq.viewInsets.bottom));
    Widget grabber = Container(
      width: grabberWidth,
      height: grabberHeight,
      decoration: BoxDecoration(
        color: ds.grabber,
        borderRadius: DsRadius.capsule(grabberHeight),
      ),
    );
    final label = dismissLabel;
    grabber = label == null
        ? ExcludeSemantics(child: grabber)
        : Semantics(
            button: true,
            label: label,
            onTap: () => Navigator.of(context).maybePop(),
            child: grabber,
          );
    final head = Padding(
      padding: const EdgeInsets.only(top: grabberTop),
      child: Center(child: grabber),
    );
    if (large) {
      return LayoutBuilder(builder: (context, box) {
        final h = box.maxHeight.isFinite
            ? (box.maxHeight - largeTopGap).clamp(0.0, double.infinity)
            : null;
        return SizedBox(
          height: h,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              head,
              Expanded(child: Padding(padding: pad, child: child)),
            ],
          ),
        );
      });
    }
    final medium = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Flexible(child: SingleChildScrollView(padding: pad, child: child)),
      ],
    );
    return LayoutBuilder(builder: (context, box) {
      if (!box.maxHeight.isFinite) return medium;
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight * mediumMinShare),
        child: medium,
      );
    });
  }
}

/// The usual content of a medium sheet (§5.19, boards `*-deny-followup`):
/// `title3` title, a `footnote` (or `subhead`) `label2` message 8 below,
/// stacked 50 buttons 24 below with 12 gaps — the content width below 400
/// (B07 x 20–382 on the iPhone, B39 x 20–355 on the cover), at most 340
/// wide from 400 on (§5.18) — and an optional `footnote` `label2` footer 16
/// below.
class DsSheetBody extends StatelessWidget {
  const DsSheetBody({
    super.key,
    required this.title,
    this.message,
    this.subheadMessage = false,
    this.buttons = const [],
    this.footer,
  });

  static const double maxButtonWidth = DsButton.primaryMaxWidth;

  /// From this content width on the buttons stop at [maxButtonWidth]
  /// (§5.18 "at most 340 wide on panes ≥ 400"); below it they fill it.
  static const double wideFrom = 400;

  final String title;
  final String? message;

  /// The message in `subhead` instead of `footnote`.
  final bool subheadMessage;

  /// Usually [DsButton]s (neutral, or one primary).
  final List<Widget> buttons;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          namesRoute: true,
          child: Text(title, style: ds.text.title3.copyWith(color: c.label)),
        ),
        if (message != null) ...[
          const SizedBox(height: DsSize.s8),
          Text(message!,
              style: (subheadMessage ? ds.text.subhead : ds.text.footnote)
                  .copyWith(color: c.label2)),
        ],
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: DsSize.s24),
          LayoutBuilder(
            builder: (context, box) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: box.maxWidth < wideFrom
                        ? double.infinity
                        : maxButtonWidth),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < buttons.length; i++) ...[
                      if (i > 0) const SizedBox(height: DsSize.s12),
                      buttons[i],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
        if (footer != null) ...[
          const SizedBox(height: DsSize.s16),
          Text(footer!, style: ds.text.footnote.copyWith(color: c.label2)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Action sheets
// ---------------------------------------------------------------------------

/// One row of an action sheet.
@immutable
class DsSheetAction<T> {
  const DsSheetAction(this.label, this.value,
      {this.destructive = false, this.semanticsIdentifier});

  final String label;
  final T value;

  /// `danger` 600 ("Log out", "Deny all 3").
  final bool destructive;
  final String? semanticsIdentifier;
}

/// Shows an action sheet (§5.19, boards `ph-logout-sheet`,
/// `ph-deny-all-sheet`): 8 from the edges of its area, group 1 (r 20,
/// [DsOverlayTokens.actionSheetFill]) with a centred `footnote` 600 title
/// and `footnote` message (`label2`, padding 16, 4 apart), then 56 rows;
/// a separate Cancel group 8 below (56, `headline` `label`). `scrim`
/// behind. Returns the chosen value; null on Cancel or a scrim tap.
/// [anchorPoint] picks the half of the unfolded Duo (R8); without one it
/// is the bottom half on Stand / Desk.
Future<T?> showDsActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<DsSheetAction<T>> actions,
  required String cancelLabel,
  String? cancelIdentifier,
  String? dismissLabel,
  Offset? anchorPoint,
  bool useRootNavigator = false,
}) {
  final ds = Ds.of(context);
  final anchor = _anchorOrDefault(context, anchorPoint);
  final room = _foldRoom(context, anchor);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: ds.colors.scrim,
    barrierLabel: dismissLabel,
    elevation: 0,
    constraints: const BoxConstraints(),
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    showDragHandle: false,
    useRootNavigator: useRootNavigator,
    anchorPoint: anchor,
    sheetAnimationStyle:
        _reduceMotion(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => _keepOffFold(
      room,
      _ActionSheet<T>(
        title: title,
        message: message,
        actions: actions,
        cancelLabel: cancelLabel,
        cancelIdentifier: cancelIdentifier,
      ),
    ),
  );
}

class _ActionSheet<T> extends StatelessWidget {
  const _ActionSheet({
    required this.title,
    required this.message,
    required this.actions,
    required this.cancelLabel,
    required this.cancelIdentifier,
  });

  static const double rowHeight = 56, margin = DsSize.s8;

  final String? title;
  final String? message;
  final List<DsSheetAction<T>> actions;
  final String cancelLabel;
  final String? cancelIdentifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final fill = ds.actionSheetFill;
    final mq = MediaQuery.of(context);
    final hasHead = title != null || message != null;

    Widget row(String label, TextStyle style, VoidCallback onTap,
            String? identifier) =>
        _HighlightRow(
          onTap: onTap,
          color: fill,
          pressedColor: c.controlPressed,
          minHeight: rowHeight,
          identifier: identifier,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: DsSize.s16, vertical: DsSize.s8),
              child: Text(label, style: style, textAlign: TextAlign.center),
            ),
          ),
        );

    final group = ClipRRect(
      borderRadius: DsRadius.actionGroupAll,
      child: ColoredBox(
        color: fill,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasHead)
                Padding(
                  padding: const EdgeInsets.all(DsSize.s16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (title != null)
                        Semantics(
                          header: true,
                          namesRoute: true,
                          child: Text(title!,
                              textAlign: TextAlign.center,
                              style: ds.text.footnoteStrong
                                  .copyWith(color: c.label2)),
                        ),
                      if (title != null && message != null)
                        const SizedBox(height: DsSize.s4),
                      if (message != null)
                        Text(message!,
                            textAlign: TextAlign.center,
                            style: ds.text.footnote.copyWith(color: c.label2)),
                    ],
                  ),
                ),
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0 || hasHead) Hairline(color: c.separator),
                row(
                  actions[i].label,
                  actions[i].destructive
                      ? ds.text.headline.copyWith(color: c.danger)
                      : ds.text.body.copyWith(color: c.label),
                  () => Navigator.of(context).pop(actions[i].value),
                  actions[i].semanticsIdentifier,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final cancel = ClipRRect(
      borderRadius: DsRadius.actionGroupAll,
      child: row(cancelLabel, ds.text.headline.copyWith(color: c.label),
          () => Navigator.of(context).pop(), cancelIdentifier),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          margin, margin, margin, margin + mq.padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(child: group),
          const SizedBox(height: margin),
          cancel,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Alerts
// ---------------------------------------------------------------------------

/// Shows an alert (§5.19, sys-controls "Alert · no default"): 300 wide,
/// `page` fill r 28, padding 20, `headline` title and `subhead` `label2`
/// message (leading-aligned), then two 48 capsules side by side (stacked
/// when the labels do not fit): Cancel (`control`) and the action
/// ([destructive]: `danger` text on `page` + 1 px `separator`).
///
/// **No default:** nothing is focused, Return does nothing, a scrim tap
/// does nothing. Never "OK / Yes / No" — name the action. Returns true only
/// when the action is chosen. [anchorPoint] picks the half of the unfolded
/// Duo (R8); without one it is the bottom half on Stand / Desk.
Future<bool> showDsAlert(
  BuildContext context, {
  required String title,
  String? message,
  required String cancelLabel,
  required String actionLabel,
  bool destructive = false,
  String? cancelIdentifier,
  String? actionIdentifier,
  Offset? anchorPoint,
  bool useRootNavigator = true,
}) async {
  final ds = Ds.of(context);
  final reduce = _reduceMotion(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final anchor = _anchorOrDefault(context, anchorPoint);
  final chosen = await navigator.push<bool>(RawDialogRoute<bool>(
    barrierDismissible: false,
    barrierColor: ds.colors.scrim,
    anchorPoint: anchor,
    transitionDuration: reduce ? DsMotion.reducedFade : _alertIn,
    pageBuilder: (context, _, __) => themes.wrap(_Alert(
      title: title,
      message: message,
      cancelLabel: cancelLabel,
      actionLabel: actionLabel,
      destructive: destructive,
      cancelIdentifier: cancelIdentifier,
      actionIdentifier: actionIdentifier,
    )),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return FadeTransition(
        opacity: curved,
        child: reduce
            ? child
            : ScaleTransition(
                scale: Tween<double>(begin: 1.1, end: 1).animate(curved),
                child: child,
              ),
      );
    },
  ));
  return chosen ?? false;
}

const Duration _alertIn = Duration(milliseconds: 250);

class _Alert extends StatelessWidget {
  const _Alert({
    required this.title,
    required this.message,
    required this.cancelLabel,
    required this.actionLabel,
    required this.destructive,
    required this.cancelIdentifier,
    required this.actionIdentifier,
  });

  static const double width = 300, buttonHeight = 48;

  final String title;
  final String? message;
  final String cancelLabel, actionLabel;
  final bool destructive;
  final String? cancelIdentifier, actionIdentifier;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final cancel = DsButton.neutral(
      label: cancelLabel,
      height: buttonHeight,
      semanticsIdentifier: cancelIdentifier,
      onPressed: () => Navigator.of(context).pop(false),
    );
    final action = DsButton.neutral(
      label: actionLabel,
      height: buttonHeight,
      destructive: destructive,
      semanticsIdentifier: actionIdentifier,
      onPressed: () => Navigator.of(context).pop(true),
    );
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(DsSize.s16),
          child: SizedBox(
            width: width,
            child: Material(
              type: MaterialType.transparency,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.page,
                  borderRadius: DsRadius.alertAll,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(DsSize.s20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        namesRoute: true,
                        child: Text(title,
                            style: ds.text.headline.copyWith(color: c.label)),
                      ),
                      if (message != null) ...[
                        const SizedBox(height: DsSize.s4),
                        Text(message!,
                            style: ds.text.subhead.copyWith(color: c.label2)),
                      ],
                      const SizedBox(height: DsSize.s20),
                      LayoutBuilder(builder: (context, box) {
                        final side = _fitsSideBySide(context, ds, box.maxWidth,
                            [cancelLabel, actionLabel]);
                        if (side) {
                          return Row(children: [
                            Expanded(child: cancel),
                            const SizedBox(width: DsSize.s12),
                            Expanded(child: action),
                          ]);
                        }
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            action,
                            const SizedBox(height: DsSize.s12),
                            cancel,
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether both labels fit on one line in half the width.
  static bool _fitsSideBySide(
      BuildContext context, Ds ds, double width, List<String> labels) {
    final half = (width - DsSize.s12) / 2 - 2 * DsSize.s20;
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    for (final l in labels) {
      final p = TextPainter(
        text: TextSpan(text: l, style: ds.text.headline),
        textScaler: scaler,
        textDirection: dir,
        maxLines: 1,
      )..layout();
      final w = p.width;
      p.dispose();
      if (w > half) return false;
    }
    return true;
  }
}

// ---------------------------------------------------------------------------
// Menus
// ---------------------------------------------------------------------------

/// One row of a [showDsMenu] menu.
@immutable
class DsMenuItem<T> {
  const DsMenuItem(this.label, this.value,
      {this.glyph,
      this.checked = false,
      this.destructive = false,
      this.semanticsIdentifier});

  final String label;
  final T value;

  /// Trailing glyph 17.
  final AppGlyph? glyph;

  /// The current item: a leading `checkmark` 17 `tint`.
  final bool checked;
  final bool destructive;
  final String? semanticsIdentifier;
}

/// The global rectangle of the widget at [context] — the anchor for
/// [showDsMenu] (pass the context of the ⋯ / title ⌄ button).
Rect dsAnchorRect(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Shows a menu (§5.19: title ⌄, ⋯): glass, rows 44, a checkmark on the
/// current item. It opens under [anchor] (above when there is no room),
/// aligned with the anchor's nearer edge, inside the half of the unfolded
/// Duo that holds the anchor, 8 from the edges. A tap outside closes it
/// with null.
Future<T?> showDsMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<DsMenuItem<T>> items,
  String? dismissLabel,
  double width = 250,
  bool useRootNavigator = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  return navigator.push<T>(_MenuRoute<T>(
    anchor: anchor,
    items: items,
    width: width,
    dismissLabel: dismissLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    reduceTransparency: ReduceTransparency.of(context),
    reduceMotion: _reduceMotion(context),
    textDirection: Directionality.of(context),
  ));
}

class _MenuRoute<T> extends PopupRoute<T> {
  _MenuRoute({
    required this.anchor,
    required this.items,
    required this.width,
    required this.dismissLabel,
    required this.themes,
    required this.reduceTransparency,
    required this.reduceMotion,
    required this.textDirection,
  });

  final Rect anchor;
  final List<DsMenuItem<T>> items;
  final double width;
  final String dismissLabel;
  final CapturedThemes themes;
  final bool reduceTransparency;
  final bool reduceMotion;
  final TextDirection textDirection;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => dismissLabel;

  @override
  Duration get transitionDuration =>
      reduceMotion ? DsMotion.reducedFade : _menuIn;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    final mq = MediaQuery.of(context);
    return themes.wrap(ReduceTransparency(
      enabled: reduceTransparency,
      child: Directionality(
        textDirection: textDirection,
        child: CustomSingleChildLayout(
          delegate: _MenuLayout(
            anchor: anchor,
            width: width,
            padding: mq.padding,
            avoid: DisplayFeatureSubScreen.avoidBounds(mq).toList(),
            textDirection: textDirection,
          ),
          child: _Menu<T>(items: items),
        ),
      ),
    ));
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOut);
    return FadeTransition(
      opacity: curved,
      child: reduceMotion
          ? child
          : ScaleTransition(
              scale: Tween<double>(begin: 0.95, end: 1).animate(curved),
              child: child,
            ),
    );
  }
}

const Duration _menuIn = Duration(milliseconds: 200);

class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout({
    required this.anchor,
    required this.width,
    required this.padding,
    required this.avoid,
    required this.textDirection,
  });

  static const double margin = DsSize.s8;

  final Rect anchor;
  final double width;
  final EdgeInsets padding;
  final List<Rect> avoid;
  final TextDirection textDirection;

  /// The part of the window (one half on the unfolded Duo) holding the
  /// anchor, inside the safe area and the 8 margin.
  Rect _area(Size size) {
    final screens =
        DisplayFeatureSubScreen.subScreensInBounds(Offset.zero & size, avoid);
    final p = anchor.center;
    Rect best = Offset.zero & size;
    var bestD = double.infinity;
    for (final s in screens) {
      final dx = p.dx < s.left
          ? s.left - p.dx
          : (p.dx > s.right ? p.dx - s.right : 0.0);
      final dy = p.dy < s.top
          ? s.top - p.dy
          : (p.dy > s.bottom ? p.dy - s.bottom : 0.0);
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = s;
      }
    }
    final safe = padding.deflateRect(Offset.zero & size);
    final inside = best.intersect(safe);
    return inside.isEmpty ? best.deflate(margin) : inside.deflate(margin);
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final area = _area(constraints.biggest);
    final w = width.clamp(0.0, area.width.clamp(0.0, double.infinity));
    return BoxConstraints(
      minWidth: w,
      maxWidth: w,
      maxHeight: area.height.clamp(0.0, double.infinity),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final area = _area(size);
    // Align with the anchor edge nearer the area's middle-out side: a
    // trailing ⋯ opens towards the leading side and the other way round.
    final trailingHalf = anchor.center.dx > area.center.dx;
    var x = trailingHalf ? anchor.right - childSize.width : anchor.left;
    x = x.clamp(area.left,
        (area.right - childSize.width).clamp(area.left, double.infinity));
    var y = anchor.bottom + margin;
    if (y + childSize.height > area.bottom) {
      final above = anchor.top - margin - childSize.height;
      y = above >= area.top ? above : area.bottom - childSize.height;
    }
    y = y.clamp(area.top, double.infinity);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      anchor != old.anchor ||
      width != old.width ||
      padding != old.padding ||
      textDirection != old.textDirection ||
      !_sameRects(avoid, old.avoid);

  static bool _sameRects(List<Rect> a, List<Rect> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _Menu<T> extends StatelessWidget {
  const _Menu({required this.items});

  static const double rowHeight = DsSize.rowSettings;

  final List<DsMenuItem<T>> items;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final anyChecked = items.any((i) => i.checked);
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: Glass(
        borderRadius: DsRadius.boxAll,
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) Hairline(color: c.separator),
                  _row(context, ds, items[i], anyChecked),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(
      BuildContext context, Ds ds, DsMenuItem<T> item, bool anyChecked) {
    final c = ds.colors;
    final fg = item.destructive ? c.danger : c.label;
    return _HighlightRow(
      onTap: () => Navigator.of(context).pop(item.value),
      color: null,
      pressedColor: ds.glass.lozenge,
      minHeight: rowHeight,
      selected: item.checked,
      identifier: item.semanticsIdentifier,
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
            horizontal: DsSize.s16, vertical: DsSize.s8),
        child: Row(children: [
          if (anyChecked) ...[
            SizedBox(
              width: 17,
              child: item.checked
                  ? Glyph(AppGlyph.checkmark, size: 17, color: c.tint)
                  : null,
            ),
            const SizedBox(width: DsSize.s8),
          ],
          Expanded(
            child: Text(item.label, style: ds.text.body.copyWith(color: fg)),
          ),
          if (item.glyph != null) ...[
            const SizedBox(width: DsSize.s8),
            Glyph(item.glyph!, size: 17, color: fg),
          ],
        ]),
      ),
    );
  }
}
