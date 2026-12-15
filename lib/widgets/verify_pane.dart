import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../glass.dart';
import '../l10n/app_localizations.dart';
import '../layout/adaptive.dart';
import '../models/auth_request.dart';
import '../providers/auth_requests_provider.dart' show HistoryEntry;
import '../utils/constants.dart' show kAuthRequestActionableWindow;
import 'auth_request_card.dart';
import 'device_icon.dart';
import 'fingerprint_phrase.dart';
import '../theme/app_tokens.dart';

// The two-pane request UI (plan DUO-21): [RequestRow] in the list pane,
// [VerifyPane] (and, in the stacked layout, [VerifyDecisionBar]) in the
// other. On a phone the list keeps its full [AuthRequestCard]s.

/// Rebuilds [builder] every second while [request] can still be answered
/// (its countdown), and once more when it expires.
class RequestTicker extends StatefulWidget {
  const RequestTicker({
    super.key,
    required this.request,
    this.clock,
    required this.builder,
  });

  final AuthRequest request;

  /// Local clock (tests pass a fixed one).
  final DateTime Function()? clock;
  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<RequestTicker> createState() => _RequestTickerState();
}

class _RequestTickerState extends State<RequestTicker> {
  Timer? _ticker;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant RequestTicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _sync() {
    final live = widget.request.isActionableAt(_now());
    if (live && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (!widget.request.isActionableAt(_now())) {
          _ticker?.cancel();
          _ticker = null;
        }
      });
    } else if (!live) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now());
}

/// Slides [child] in from the seam by [distance] and fades it in, over
/// [duration] on [appSpring], when it is first shown and whenever
/// [revealKey] changes (another request, another tier). Instant under
/// Reduce Motion. [from] points from the child's place towards the seam.
class SeamReveal extends StatefulWidget {
  const SeamReveal({
    super.key,
    required this.from,
    required this.revealKey,
    required this.child,
  });

  final Offset from;
  final Object? revealKey;
  final Widget child;

  static const double distance = 24;
  static const Duration duration = Duration(milliseconds: 450);

  @override
  State<SeamReveal> createState() => _SeamRevealState();
}

class _SeamRevealState extends State<SeamReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: SeamReveal.duration);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _play();
  }

  @override
  void didUpdateWidget(covariant SeamReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealKey != widget.revealKey) _play();
  }

  void _play() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final t = appSpring.transform(_controller.value);
          return Opacity(
            opacity: t.clamp(0.0, 1.0),
            // VoiceOver keeps the pane while it fades in.
            alwaysIncludeSemantics: true,
            child: Transform.translate(
              offset: widget.from * (SeamReveal.distance * (1 - t)),
              child: child,
            ),
          );
        },
      );
}

/// A neutral ring of the 5-minute window that is left.
class CountdownRing extends StatelessWidget {
  const CountdownRing({super.key, required this.fraction, this.size = 18});

  /// 1 = the whole window left, 0 = expired.
  final double fraction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(
            fraction: fraction.clamp(0.0, 1.0),
            // A tenth of the ring: 4 pt for the Verify pane's 40 pt ring.
            stroke: size >= 32 ? size / 10 : 2.5,
            color: cs.onSurfaceVariant,
            track: cs.outlineVariant.withValues(
                alpha: AppTokens.of(context).palette.ringTrackAlpha),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.stroke,
    required this.color,
    required this.track,
  });

  final double fraction;
  final double stroke;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect, paint..color = track);
    if (fraction > 0) {
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * fraction, false,
          paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction ||
      old.stroke != stroke ||
      old.color != color ||
      old.track != track;
}

/// One pending request in the list pane: device, address (with its trust
/// in words) and time left. A tap selects it for the Verify pane; the
/// selected row has a neutral frame (the accent is Approve's) and says so
/// to assistive technology.
///
/// The style's [AppComponents.requestList] picks the look: a rounded row
/// ([RequestListLayout.cards], mockup A: icon tile, name, "IP · Known IP",
/// the time in mono, orange under a minute) or a row of a table under
/// [RequestTableHeader] ([RequestListLayout.table]: Device / Address /
/// Time left).
class RequestRow extends StatelessWidget {
  const RequestRow({
    super.key,
    required this.request,
    required this.selected,
    required this.onTap,
    required this.index,
    this.ipTrust,
    this.clock,
  });

  final AuthRequest request;
  final bool selected;
  final VoidCallback onTap;

  /// Position in the list (its id: `request_row_<index>`).
  final int index;

  /// The address's trust from history (see [AuthRequestCard.ipTrust]).
  final bool? ipTrust;
  final DateTime Function()? clock;

  /// The row's side gutter in the list pane.
  static const double gutter = 20;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = AppTokens.of(context);
    final table = t.components.requestList == RequestListLayout.table;
    return RequestTicker(
      request: request,
      clock: clock,
      builder: (context, now) {
        final expired = !request.isActionableAt(now);
        final remaining = request.remaining(now);
        final urgent = !expired && remaining < const Duration(minutes: 1);
        final time = Text(
          expired ? l.requestExpired : formatCountdown(remaining),
          key: const ValueKey('request_row_time'),
          textAlign: TextAlign.end,
          style: t.text
              .monoStyle(
            size: t.text.footnote,
            weight: expired || urgent ? t.text.semibold : t.text.medium,
            color: expired
                ? cs.error
                : urgent
                    ? t.palette.pinWarningText
                    : cs.onSurfaceVariant,
          )
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        );
        final Widget address = table
            // A table cell: the whole address on one line, scaled down to
            // its column rather than cut (a long IPv6, large text).
            ? FittedBox(
                key: const ValueKey('request_row_address'),
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  request.requestIpAddress,
                  style: t.text
                      .monoStyle(size: t.text.footnote, weight: t.text.medium)
                      .copyWith(color: cs.onSurfaceVariant),
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  softWrap: false,
                ),
              )
            : Text(
                request.requestIpAddress,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
                textDirection: TextDirection.ltr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
        final trust = ipTrust;
        final Widget content = table
            ? _tableRow(context, t, theme, l, address, trust, time)
            : _cardRow(context, t, theme, l, address, trust, time);
        return MergeSemantics(
          child: Semantics(
            identifier: 'request_row_$index',
            button: true,
            selected: selected,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Pressable(child: content),
            ),
          ),
        );
      },
    );
  }

  Widget _cardRow(
    BuildContext context,
    AppTokens t,
    ThemeData theme,
    AppLocalizations l,
    Widget address,
    bool? trust,
    Widget time,
  ) {
    final cs = theme.colorScheme;
    final contrast = MediaQuery.highContrastOf(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: gutter, vertical: 4),
      padding: t.density.rowPadding,
      decoration: ShapeDecoration(
        color: t.palette.card,
        shape: t.shapes.rounded(
          t.shapes.tile,
          side: selected
              ? BorderSide(
                  color: t.palette.selectedFrame ??
                      cs.onSurface
                          .withValues(alpha: t.palette.selectedFrameAlpha),
                  width: 1.5)
              : BorderSide(
                  color: contrast
                      ? t.palette.hairlineHighContrast
                      : t.palette.hairline,
                ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            DeviceIcon(
              deviceName: request.requestDeviceType,
              typeValue: request.requestDeviceTypeValue,
              size: 40,
              // The selected request's tile in the accent (mockups A, C).
              tint: selected ? cs.primary : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    request.requestDeviceType,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: t.text.subhead,
                      fontWeight: t.text.semibold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  // "203.0.113.7 · Known IP": the trust in words (A7).
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      address,
                      if (trust != null)
                        Text(
                          ' · ${trust ? l.ipTrusted : l.ipDenied}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // Time left at the row's trailing edge, never wider than half
            // the row (large text wraps it instead of squeezing the name).
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
              child: time,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableRow(
    BuildContext context,
    AppTokens t,
    ThemeData theme,
    AppLocalizations l,
    Widget address,
    bool? trust,
    Widget time,
  ) {
    final cs = theme.colorScheme;
    // The address column: the address, and under it what the app knows
    // of it ("known" / "denied", mockup B), in the label face.
    if (trust != null) {
      address = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          address,
          Text(
            t.text.labelText(trust ? l.ipTrusted : l.ipDenied),
            semanticsLabel: AppTypography.spoken(
                trust ? l.ipTrusted : l.ipDenied,
                t.text.labelText(trust ? l.ipTrusted : l.ipDenied)),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.text.label(theme.textTheme.labelSmall?.copyWith(
              color: trust ? t.palette.successText : cs.error,
            )),
          ),
        ],
      );
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: gutter),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: selected
            ? cs.onSurface.withValues(alpha: t.palette.noticeTintAlpha)
            : null,
        border: Border(bottom: BorderSide(color: t.palette.hairline)),
      ),
      // The selected row: a bar along its start edge (mockup B), in the
      // text colour — the accent is kept for Approve and the active tab —
      // drawn over the row so the content does not move.
      foregroundDecoration: selected
          ? BoxDecoration(
              border: BorderDirectional(
                  start: BorderSide(color: cs.onSurface, width: 3)),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            flex: RequestTableHeader.flex[0],
            child: Row(
              children: [
                DeviceIcon(
                  deviceName: request.requestDeviceType,
                  typeValue: request.requestDeviceTypeValue,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    request.requestDeviceType,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: t.text.semibold,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(flex: RequestTableHeader.flex[1], child: address),
          const SizedBox(width: 8),
          Expanded(
            flex: RequestTableHeader.flex[2],
            child:
                Align(alignment: AlignmentDirectional.centerEnd, child: time),
          ),
        ],
      ),
    );
  }
}

/// The column titles of the history as a table (a table style, mockup B):
/// device, address, answer. Skipped by screen readers like
/// [RequestTableHeader]; each row says it all.
class HistoryTableHeader extends StatelessWidget {
  const HistoryTableHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final t = AppTokens.of(context);
    final style = t.text.label(theme.textTheme.labelSmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    Widget cell(String text, int i, {bool end = false}) => Expanded(
          flex: RequestTableHeader.flex[i],
          child: Text(
            t.text.labelText(text),
            style: style,
            textAlign: end ? TextAlign.end : TextAlign.start,
          ),
        );
    return Semantics(
      identifier: 'history_table_header',
      container: true,
      child: ExcludeSemantics(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: RequestRow.gutter),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.palette.hairline)),
          ),
          child: Row(
            children: [
              cell(l.requestTableDevice, 0),
              const SizedBox(width: 8),
              cell(l.requestTableAddress, 1),
              const SizedBox(width: 8),
              cell(l.requestTableAnswer, 2, end: true),
            ],
          ),
        ),
      ),
    );
  }
}

/// One answered request as a table row (a table style): the device, the
/// address (whole, scaled into its column), and the answer with when.
class HistoryTableRow extends StatelessWidget {
  const HistoryTableRow({super.key, required this.entry, required this.ago});

  final HistoryEntry entry;

  /// When it was answered, as text ("2 min ago").
  final String ago;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final t = AppTokens.of(context);
    final answer = entry.approved ? l.approved : l.denied;
    final color = entry.approved ? t.palette.successText : cs.error;
    return MergeSemantics(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: RequestRow.gutter),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.palette.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: RequestTableHeader.flex[0],
              child: Row(
                children: [
                  DeviceIcon(deviceName: entry.deviceType, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.deviceType,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: t.text.semibold),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: RequestTableHeader.flex[1],
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    entry.ipAddress,
                    style: t.text
                        .monoStyle(size: t.text.footnote, weight: t.text.medium)
                        .copyWith(color: cs.onSurfaceVariant),
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: RequestTableHeader.flex[2],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    t.text.labelText(answer),
                    semanticsLabel:
                        AppTypography.spoken(answer, t.text.labelText(answer)),
                    textAlign: TextAlign.end,
                    style: t.text.label(
                        theme.textTheme.labelSmall?.copyWith(color: color)),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    ago,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The column headers over the list pane's [RequestRow]s when the style
/// lists requests as a table ([RequestListLayout.table]).
class RequestTableHeader extends StatelessWidget {
  const RequestTableHeader({super.key});

  /// The columns' flex: device, address, time left.
  static const List<int> flex = [5, 4, 3];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final t = AppTokens.of(context);
    final style = t.text.label(theme.textTheme.labelSmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    Widget cell(String text, int i, {bool end = false}) => Expanded(
          flex: flex[i],
          child: Text(
            t.text.labelText(text),
            style: style,
            textAlign: end ? TextAlign.end : TextAlign.start,
          ),
        );
    // Column titles only repeat what each row says (its device, address,
    // time left are read with it): screen readers skip them. The id stays
    // on an empty node for UI tests.
    return Semantics(
      identifier: 'request_table_header',
      container: true,
      child: ExcludeSemantics(
          child: Container(
        margin: const EdgeInsets.symmetric(horizontal: RequestRow.gutter),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.palette.hairline)),
        ),
        child: Row(
          children: [
            cell(l.requestTableDevice, 0),
            const SizedBox(width: 8),
            cell(l.requestTableAddress, 1),
            const SizedBox(width: 8),
            cell(l.requestTableTimeLeft, 2, end: true),
          ],
        ),
      )),
    );
  }
}

/// The Verify pane: the selected request, read in full — device in 22 pt,
/// the address with its trust, the fingerprint phrase as large tiles —
/// and, unless the decision lives in the other pane ([showDecision] false,
/// the stacked layout), Deny and Approve at its foot.
///
/// A style with a pane tint ([AppPalette.paneTint]; Night Glass, plan
/// STY-04, mockup A) draws all of it on the pane itself — no card: the
/// device with "Requested … ago" and a countdown ring, the address in a
/// trust chip (shield, mono IP, "Known IP"), a "FINGERPRINT PHRASE"
/// eyebrow over numbered tiles and a help line, and the buttons pinned to
/// the pane's foot with what Approve asks for under them
/// ([approveCaption]). A style without one keeps the content card.
///
/// In the stacked layout's upper pane ([stacked]) the request is laid out
/// to fit above the fold: the phrase first, in denser tiles without its
/// visible label (it stays the phrase's spoken label), then the address.
/// [onFitChanged] reports whether all of it (everything above the buttons)
/// fits in the pane without scrolling; the screen keeps the buttons in the
/// lower pane only while it does, and puts them after the phrase here
/// ([showDecision]) when it does not — nobody approves a phrase they could
/// not see. The buttons come last, so moving them never changes the
/// answer.
///
/// The selection belongs to the screen and never moves by itself: when the
/// selected request is gone ([request] null, [vanished] its last state) the
/// pane says "No longer pending", with how it was answered here if it was
/// ([outcome]), and offers no buttons. With nothing selected it shows a
/// quiet placeholder centred in the pane.
class VerifyPane extends StatelessWidget {
  const VerifyPane({
    super.key,
    required this.request,
    this.vanished,
    this.outcome,
    this.ipTrust,
    this.isLoading = false,
    required this.onApprove,
    required this.onDeny,
    this.clock,
    this.showDecision = true,
    this.stacked = false,
    this.onFitChanged,
    this.seamSide = const Offset(-1, 0),
    this.extraBottom = 0,
    this.approveCaption,
  });

  /// The selected request while it is pending.
  final AuthRequest? request;

  /// The selected request's last state once it is gone.
  final AuthRequest? vanished;

  /// How the vanished request was answered on this device, if it was.
  final HistoryEntry? outcome;
  final bool? ipTrust;
  final bool isLoading;
  final VoidCallback onApprove;
  final VoidCallback onDeny;
  final DateTime Function()? clock;
  final bool showDecision;

  /// The stacked layout's upper pane ("read on top"): see the class comment.
  final bool stacked;

  /// Whether everything above the buttons fits in the pane's viewport, after
  /// each layout that changes the answer (and the first one).
  final ValueChanged<bool>? onFitChanged;

  /// Direction from the pane towards the seam (the reveal comes from it).
  final Offset seamSide;

  /// Room under the content for something floating over the pane (the
  /// demo '+' button), on top of the bottom inset.
  final double extraBottom;

  /// What Approve asks for before it sends ("Approve asks for Touch ID"),
  /// under the buttons on a tinted pane; null = nothing (the per-approval
  /// biometrics are off).
  final String? approveCaption;

  /// Whether [context]'s style draws the request on the pane itself.
  static bool onPaneOf(BuildContext context) =>
      AppTokens.of(context).palette.paneTint != null;

  /// The cards' margin in the pane (a style without a pane tint).
  static const EdgeInsets _cardMargin =
      EdgeInsets.symmetric(horizontal: 20, vertical: 8);

  /// The content's inset on a tinted pane: the request starts where a
  /// card's content would, a little closer to the pane's edges.
  static const EdgeInsets paneInset = EdgeInsets.fromLTRB(16, 12, 16, 8);

  /// Space taken above and below the content (inside the scroll padding).
  static EdgeInsets _frame(bool onPane) =>
      onPane ? paneInset : _cardMargin + const EdgeInsets.all(20);

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final onPane = onPaneOf(context);
    final frame = _frame(onPane);
    return LayoutBuilder(
      builder: (context, constraints) {
        final sides = centeredColumnInsets(constraints.maxWidth, padding);
        final scrollPadding = EdgeInsets.fromLTRB(
          sides.left,
          padding.top + 8,
          sides.right,
          padding.bottom + 16 + extraBottom,
        );
        final live = request;
        final gone = vanished;
        if (live == null && gone == null) {
          // Side by side: centred on the window's middle like the list's
          // placeholder beside it (one line across both panes), so as much
          // room below as the bar takes above; the demo's '+' button in the
          // corner is not in its way. Stacked: centred under the bar.
          return _placeholder(
            context,
            constraints,
            stacked
                ? scrollPadding
                : scrollPadding.copyWith(
                    bottom: math.max(scrollPadding.top, padding.bottom + 16),
                  ),
          );
        }
        return SingleChildScrollView(
          padding: scrollPadding,
          child: SeamReveal(
            from: seamSide,
            revealKey: live?.id ?? 'gone:${gone!.id}',
            child: live != null
                ? RequestTicker(
                    request: live,
                    clock: clock,
                    builder: (context, now) => _request(
                      context,
                      live,
                      now,
                      constraints.maxWidth,
                      // The room for the content above the buttons: the
                      // viewport less the padding and the frame (card
                      // margin and padding, or the pane inset) around it.
                      constraints.maxHeight -
                          scrollPadding.top -
                          frame.top -
                          frame.bottom,
                      // Side by side, the request reaches down the whole
                      // pane, so Deny and Approve sit at its foot, in the
                      // thumb's reach, not mid-screen.
                      fillHeight: !stacked &&
                              showDecision &&
                              constraints.maxHeight.isFinite
                          // The card's margin is inside this height.
                          ? math.max(0.0,
                              constraints.maxHeight - scrollPadding.vertical)
                          : 0,
                    ),
                  )
                : _gone(context, gone!),
          ),
        );
      },
    );
  }

  Widget _placeholder(
    BuildContext context,
    BoxConstraints constraints,
    EdgeInsets scrollPadding,
  ) {
    final theme = Theme.of(context);
    final l = AppLocalizations.of(context)!;
    return SingleChildScrollView(
      padding: scrollPadding,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight:
              math.max(0, constraints.maxHeight - scrollPadding.vertical),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Semantics(
              identifier: 'verify_empty',
              container: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.fingerprint,
                    size: 64,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l.verifyPaneEmpty,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The request's frame: a content card, or (a tinted pane) only the
  /// pane's inset.
  Widget _frameAround(BuildContext context, Widget child) => onPaneOf(context)
      ? Padding(padding: paneInset, child: child)
      : ContentCard(
          margin: _cardMargin,
          padding: const EdgeInsets.all(20),
          child: child,
        );

  /// Device icon, name (and under it [subtitle]) and [end] at the row's
  /// end.
  Widget _header(
    BuildContext context,
    AuthRequest r,
    Widget? end, {
    Widget? subtitle,
  }) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final onPane = onPaneOf(context);
    // Already large: at most 1.6× under big text, and up to three lines,
    // so a long device name is never cut at text ×2.
    final name = Text(
      r.requestDeviceType,
      style: theme.textTheme.titleLarge?.copyWith(
        fontSize: tokens.text.title2,
        fontWeight: tokens.text.bold,
      ),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceIcon(
            deviceName: r.requestDeviceType,
            typeValue: r.requestDeviceTypeValue,
            size: onPane ? 48 : 44,
          ),
          SizedBox(width: onPane ? 14 : 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: onPane ? 2 : 6),
              child: subtitle == null
                  ? name
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, const SizedBox(height: 4), subtitle],
                    ),
            ),
          ),
          if (end != null) ...[
            const SizedBox(width: 8),
            // At most half the row: with large text it wraps instead of
            // pushing the device name out.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
              child: end,
            ),
          ],
        ],
      ),
    );
  }

  Widget _request(
    BuildContext context,
    AuthRequest r,
    DateTime now,
    double paneWidth,
    double room, {
    double fillHeight = 0,
  }) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final cs = theme.colorScheme;
    final onPane = onPaneOf(context);
    final remaining = r.remaining(now);
    final expired = !r.isActionableAt(now);
    final urgent = !expired && remaining < const Duration(minutes: 1);
    final fingerprint = r.fingerprint;
    final captured = ApproveBlock.capturedOf(context);
    final canApprove =
        !expired && fingerprint != null && !isLoading && !captured;
    final secondary =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final fraction = expired
        ? 0.0
        : remaining.inMilliseconds /
            kAuthRequestActionableWindow.inMilliseconds;
    final timeColor = expired
        ? cs.error
        : urgent
            ? (onPane ? tokens.palette.pinWarningText : cs.error)
            : cs.onSurfaceVariant;

    final Widget header;
    if (onPane) {
      // The ring with the time under it; the age under the name.
      header = _header(
        context,
        r,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CountdownRing(size: 40, fraction: fraction),
            const SizedBox(height: 2),
            Semantics(
              identifier: 'text_request_countdown',
              child: Text(
                expired ? l.requestExpired : formatCountdown(remaining),
                textAlign: TextAlign.center,
                semanticsLabel: expired
                    ? null
                    : l.requestTimeLeft(formatCountdown(remaining)),
                style: tokens.text
                    .monoStyle(
                  size: tokens.text.caption1,
                  weight: expired || urgent
                      ? tokens.text.semibold
                      : tokens.text.medium,
                  color: timeColor,
                )
                    .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
          ],
        ),
        subtitle: r.hasCreationDate
            ? Text(
                l.requestedAgo(requestAgeText(l, r.age(now))),
                style: secondary?.copyWith(fontSize: tokens.text.footnote),
              )
            : null,
      );
    } else {
      header = _header(
        context,
        r,
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (r.hasCreationDate)
              Text(
                requestAgeText(l, r.age(now)),
                style: secondary,
                textAlign: TextAlign.end,
              ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CountdownRing(fraction: fraction),
                const SizedBox(width: 6),
                Flexible(
                  child: Semantics(
                    identifier: 'text_request_countdown',
                    child: Text(
                      expired
                          ? l.requestExpired
                          : l.requestTimeLeft(formatCountdown(remaining)),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: timeColor,
                        fontWeight:
                            expired || urgent ? tokens.text.semibold : null,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final contrast = MediaQuery.highContrastOf(context);
    final trust = ipTrust;
    // The address with its trust: a frame (green: approved here before,
    // red: denied, grey: never seen) — on a tinted pane a tinted chip with
    // a shield — and the status in words.
    // On the chip the text-safe green (≥ 4.5:1 on the light pane too).
    final trustColor = switch (trust) {
      true => onPane ? tokens.palette.pinOkText : tokens.palette.success,
      false => cs.error,
      null => cs.onSurfaceVariant,
    };
    final ipFrame = MergeSemantics(
      child: Semantics(
        identifier: 'text_request_ip',
        container: true,
        child: Container(
          key: const ValueKey('verify_ip_frame'),
          padding: onPane
              ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
              : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: ShapeDecoration(
            color: onPane && trust != null
                ? trustColor.withValues(alpha: tokens.palette.noticeTintAlpha)
                : null,
            shape: tokens.shapes.rounded(
              tokens.shapes.control,
              side: BorderSide(
                color: trustFrameColor(trust, cs, tokens.palette,
                    highContrast: contrast),
                width: AuthRequestCard.trustFrameWidth,
              ),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment:
                  onPane ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                Icon(
                  onPane
                      ? switch (trust) {
                          true => Icons.verified_user_outlined,
                          false => Icons.gpp_bad_outlined,
                          null => Icons.shield_outlined,
                        }
                      : Icons.public,
                  size: 18,
                  color: onPane ? trustColor : cs.onSurfaceVariant,
                ),
                SizedBox(width: onPane ? 10 : 8),
                Expanded(
                  child: Text(
                    r.requestIpAddress,
                    style: onPane
                        ? tokens.text.monoStyle(
                            size: tokens.text.subhead,
                            weight: tokens.text.medium,
                            color: cs.onSurface,
                          )
                        : theme.textTheme.bodyMedium,
                    // An address reads left to right, but sits next to its
                    // icon: at the start of the line in either direction.
                    textDirection: TextDirection.ltr,
                    textAlign: Directionality.of(context) == TextDirection.rtl
                        ? TextAlign.right
                        : TextAlign.left,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (trust != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: TrustStatus(trusted: trust, chip: onPane),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    final Widget phrase;
    if (fingerprint == null) {
      phrase = Semantics(
        identifier: 'text_fingerprint_unavailable',
        child: RequestNotice(
          icon: Icons.gpp_bad_outlined,
          text: l.fingerprintUnavailable,
          color: cs.error,
        ),
      );
    } else if (stacked) {
      // Above the fold: denser tiles, the label only spoken.
      phrase = FingerprintPhrase.hero(
        phrase: fingerprint,
        fontSize: tokens.text.title2,
        dense: true,
        semanticsLabel: l.fingerprintLabel,
      );
    } else {
      phrase = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onPane)
            Text(
              tokens.components.askCopy
                  ? l.verifySameWords
                  : tokens.text.eyebrowText(l.fingerprintLabel),
              // Read as the label it is, not spelled out in capitals.
              semanticsLabel: tokens.components.askCopy
                  ? l.verifySameWords
                  : l.fingerprintLabel,
              style: tokens.text.eyebrow(secondary?.copyWith(
                fontSize: tokens.text.footnote,
              )),
            )
          else
            Text(
              l.fingerprintLabel,
              style: theme.textTheme.labelLarge
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          const SizedBox(height: 10),
          // On a tinted pane the style's tile size (23 pt); in a card
          // 24 pt where the pane is roomy, 22 pt in the Duo's panes.
          FingerprintPhrase.hero(
            phrase: fingerprint,
            fontSize: onPane
                ? null
                : paneWidth >= 520
                    ? tokens.text.code
                    : tokens.text.title2,
          ),
          if (onPane) ...[
            const SizedBox(height: 10),
            Text(
              l.verifyPhraseHelp,
              style: secondary?.copyWith(
                fontSize: tokens.text.footnote,
                height: 1.45,
              ),
            ),
          ],
        ],
      );
    }

    // Daylight asks (mockup C): the question over the request.
    final ask = onPane && tokens.components.askCopy;
    Widget info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (ask) ...[
          Semantics(
            identifier: 'text_verify_question',
            header: true,
            child: Text(
              l.verifyIsThisYou,
              style: tokens.text.eyebrow(secondary?.copyWith(
                fontSize: tokens.text.footnote,
              )),
            ),
          ),
          const SizedBox(height: 10),
        ],
        header,
        if (stacked) ...[
          const SizedBox(height: 12),
          phrase,
          const SizedBox(height: 12),
          ipFrame,
        ] else ...[
          SizedBox(height: onPane ? 16 : 14),
          ipFrame,
          SizedBox(height: onPane ? 18 : 18),
          phrase,
        ],
        if (expired) ...[
          const SizedBox(height: 12),
          RequestNotice(
            icon: Icons.timer_off_outlined,
            text: l.requestExpiredHint,
            color: cs.onSurfaceVariant,
          ),
        ],
        // Said here, above the fold, also when the buttons are in the
        // lower pane.
        if (captured && !expired && fingerprint != null) ...[
          const SizedBox(height: 12),
          const CaptureBlockedNotice(),
        ],
      ],
    );
    final onFit = onFitChanged;
    if (onFit != null) {
      info = _FitProbe(room: room, onFitChanged: onFit, child: info);
    }

    // Only while Approve can be used: blocked (capture, expired, no
    // phrase) it asks for nothing.
    final caption =
        expired || fingerprint == null || captured ? null : approveCaption;
    final Widget? decision = !showDecision
        ? null
        : onPane
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  decisionFocusGroup(DecisionButtons(
                    flex: const [1, 1.4],
                    stack: tokens.components.stackDecision,
                    children: requestDecisionButtons(
                      l: l,
                      cs: cs,
                      tonalDeny: tokens.components.stackDecision,
                      asks: tokens.components.askCopy,
                      isLoading: isLoading,
                      canApprove: canApprove,
                      onDeny: onDeny,
                      onApprove: onApprove,
                      height: tokens.density.paneButtonHeight,
                      labelStyle: theme.textTheme.labelLarge?.copyWith(
                        fontSize: tokens.text.callout,
                        fontWeight: tokens.text.semibold,
                      ),
                    ),
                  )),
                  if (caption != null) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      identifier: 'text_approve_caption',
                      child: Text(
                        caption,
                        textAlign: TextAlign.center,
                        style: secondary,
                      ),
                    ),
                  ],
                ],
              )
            : decisionFocusGroup(DecisionButtons(
                stack: tokens.components.stackDecision,
                children: requestDecisionButtons(
                  l: l,
                  cs: cs,
                  tonalDeny: tokens.components.stackDecision,
                  height: tokens.components.stackDecision
                      ? tokens.density.paneButtonHeight
                      : null,
                  isLoading: isLoading,
                  canApprove: canApprove,
                  onDeny: onDeny,
                  onApprove: onApprove,
                ),
              ));

    return Semantics(
      identifier: 'verify_pane',
      container: true,
      explicitChildNodes: true,
      child: ConstrainedBox(
        // At least [fillHeight] tall (0 = as tall as the content): the
        // column then spreads its two parts, the request on top and the
        // buttons at the foot. Taller content scrolls as before.
        constraints: BoxConstraints(minHeight: fillHeight),
        child: _frameAround(
          context,
          Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              info,
              if (decision != null)
                Padding(
                  padding: EdgeInsets.only(top: onPane ? 24 : 20),
                  child: decision,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _gone(BuildContext context, AuthRequest r) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final answered = outcome;
    return Semantics(
      identifier: 'verify_gone',
      container: true,
      child: _frameAround(
        context,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(context, r, null),
            const SizedBox(height: 16),
            if (answered != null) ...[
              _OutcomeBadge(approved: answered.approved),
              const SizedBox(height: 12),
            ],
            Text(l.requestNoLongerPending, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            RequestNotice(
              icon: Icons.hourglass_disabled_outlined,
              text: l.requestNoLongerPendingHint,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

/// "Approved" / "Denied" with its mark springing in (instant under Reduce
/// Motion): the end of the approval sequence after the button's spinner.
class _OutcomeBadge extends StatelessWidget {
  const _OutcomeBadge({required this.approved});

  final bool approved;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // The text-safe green: the icon and the word ≥ 4.5:1 (FIN-P11).
    final color = approved
        ? AppTokens.of(context).palette.successText
        : theme.colorScheme.error;
    final instant = MediaQuery.disableAnimationsOf(context);
    return Row(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: instant ? 1 : 0, end: 1),
          duration: instant ? Duration.zero : SeamReveal.duration,
          curve: appSpring,
          builder: (context, t, child) =>
              Transform.scale(scale: math.max(0, t), child: child),
          child: Icon(
            approved ? Icons.check_circle : Icons.cancel,
            color: color,
            size: 28,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            approved ? l.approved : l.denied,
            style: theme.textTheme.titleMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// Deny and Approve for the selected request in the stacked layout's lower
/// pane ("read on top, decide below"), in the list's column. Nothing when
/// no request is pending under them.
class VerifyDecisionBar extends StatelessWidget {
  const VerifyDecisionBar({
    super.key,
    required this.request,
    this.isLoading = false,
    required this.onApprove,
    required this.onDeny,
    this.clock,
  });

  final AuthRequest? request;
  final bool isLoading;
  final VoidCallback onApprove;
  final VoidCallback onDeny;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final live = request;
    if (live == null) return const SizedBox.shrink();
    final l = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final padding = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final sides = centeredColumnInsets(constraints.maxWidth, padding);
        return Padding(
          padding: EdgeInsets.fromLTRB(
              sides.left + 20, padding.top + 8, sides.right + 20, 8),
          child: RequestTicker(
            request: live,
            clock: clock,
            builder: (context, now) => Semantics(
              identifier: 'verify_decision',
              container: true,
              explicitChildNodes: true,
              child: decisionFocusGroup(DecisionButtons(
                stack: tokens.components.stackDecision,
                children: requestDecisionButtons(
                  l: l,
                  cs: cs,
                  tonalDeny: tokens.components.stackDecision,
                  asks: tokens.components.askCopy,
                  height: tokens.components.stackDecision
                      ? tokens.density.paneButtonHeight
                      : null,
                  isLoading: isLoading,
                  canApprove: live.isActionableAt(now) &&
                      live.fingerprint != null &&
                      !isLoading &&
                      !ApproveBlock.capturedOf(context),
                  onDeny: onDeny,
                  onApprove: onApprove,
                ),
              )),
            ),
          ),
        );
      },
    );
  }
}

/// Reports through [onFitChanged] whether its child's height is at most
/// [room], after the layout that first decides it and each one that changes
/// it. Measured from layout sizes, not painted positions, so the Verify
/// pane's slide-in does not sway the answer.
class _FitProbe extends SingleChildRenderObjectWidget {
  const _FitProbe({
    required this.room,
    required this.onFitChanged,
    required super.child,
  });

  final double room;
  final ValueChanged<bool> onFitChanged;

  @override
  _RenderFitProbe createRenderObject(BuildContext context) =>
      _RenderFitProbe(room, onFitChanged);

  @override
  void updateRenderObject(BuildContext context, _RenderFitProbe renderObject) {
    renderObject
      ..room = room
      ..onFitChanged = onFitChanged;
  }
}

class _RenderFitProbe extends RenderProxyBox {
  _RenderFitProbe(this._room, this.onFitChanged);

  ValueChanged<bool> onFitChanged;
  bool? _reported;

  double get room => _room;
  double _room;
  set room(double value) {
    if (value == _room) return;
    _room = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    // A hair of slack for sub-pixel rounding.
    final fits = size.height <= _room + 0.5;
    if (fits == _reported) return;
    _reported = fits;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (attached && _reported == fits) onFitChanged(fits);
    });
  }
}
