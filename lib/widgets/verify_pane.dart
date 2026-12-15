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
            color: cs.onSurfaceVariant,
            track: cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.5;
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
      old.fraction != fraction || old.color != color || old.track != track;
}

/// One pending request in the list pane: device, address and time left.
/// A tap selects it for the Verify pane; the selected row has a neutral
/// frame (the accent is Approve's) and says so to assistive technology.
class RequestRow extends StatelessWidget {
  const RequestRow({
    super.key,
    required this.request,
    required this.selected,
    required this.onTap,
    required this.index,
    this.clock,
  });

  final AuthRequest request;
  final bool selected;
  final VoidCallback onTap;

  /// Position in the list (its id: `request_row_<index>`).
  final int index;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return RequestTicker(
      request: request,
      clock: clock,
      builder: (context, now) {
        final expired = !request.isActionableAt(now);
        final remaining = request.remaining(now);
        final urgent = !expired && remaining < const Duration(minutes: 1);
        return MergeSemantics(
          child: Semantics(
            identifier: 'request_row_$index',
            button: true,
            selected: selected,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Pressable(
                child: ContentCard(
                  margin:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
                  padding: const EdgeInsets.all(14),
                  borderColor:
                      selected ? cs.onSurface.withValues(alpha: 0.55) : null,
                  borderWidth: selected ? 1.5 : null,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final rowWidth = box.maxWidth;
                      return Row(
                        children: [
                          DeviceIcon(
                            deviceName: request.requestDeviceType,
                            typeValue: request.requestDeviceTypeValue,
                            size: 32,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  request.requestDeviceType,
                                  style: theme.textTheme.titleSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  request.requestIpAddress,
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                  textDirection: TextDirection.ltr,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          // Time left at the row's trailing edge: a small
                          // neutral ring and the m:ss, never wider than half the
                          // row (large text wraps it instead of squeezing the
                          // device name out).
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: rowWidth / 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CountdownRing(
                                  key: const ValueKey('request_row_ring'),
                                  size: 14,
                                  fraction: expired
                                      ? 0
                                      : remaining.inMilliseconds /
                                          kAuthRequestActionableWindow
                                              .inMilliseconds,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    expired
                                        ? l.requestExpired
                                        : formatCountdown(remaining),
                                    textAlign: TextAlign.end,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: expired || urgent
                                          ? cs.error
                                          : cs.onSurfaceVariant,
                                      fontWeight: expired || urgent
                                          ? AppTokens.of(context).text.semibold
                                          : null,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The Verify pane: the selected request, read in full — device in 22 pt,
/// the address in its trust frame, the fingerprint phrase as large tiles —
/// and, unless the decision lives in the other pane ([showDecision] false,
/// the stacked layout), Deny and Approve at its foot.
///
/// In the stacked layout's upper pane ([stacked]) the card is laid out to
/// fit above the fold: the phrase first, in denser 22 pt tiles without its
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

  /// Room under the card for something floating over the pane (the demo
  /// '+' button), on top of the bottom inset.
  final double extraBottom;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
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
                    builder: (context, now) => _card(
                      context,
                      live,
                      now,
                      constraints.maxWidth,
                      // The room for the card's content above the buttons:
                      // the viewport less the padding and the card's
                      // margin and padding above it and its padding below.
                      constraints.maxHeight - scrollPadding.top - 8 - 20 - 20,
                      // Side by side, the card reaches down the whole pane,
                      // so Deny and Approve sit at its foot, in the thumb's
                      // reach, not mid-screen.
                      fillHeight: !stacked &&
                              showDecision &&
                              constraints.maxHeight.isFinite
                          // The card's margin is inside this height.
                          ? math.max(0.0,
                              constraints.maxHeight - scrollPadding.vertical)
                          : 0,
                    ),
                  )
                : _goneCard(context, gone!),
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

  Widget _header(BuildContext context, AuthRequest r, Widget? end) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    return LayoutBuilder(
      builder: (context, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DeviceIcon(
            deviceName: r.requestDeviceType,
            typeValue: r.requestDeviceTypeValue,
            size: 44,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                r.requestDeviceType,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: tokens.text.title2,
                  fontWeight: tokens.text.bold,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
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

  /// The cards' margin in the pane.
  static const EdgeInsets _cardMargin =
      EdgeInsets.symmetric(horizontal: 20, vertical: 8);

  Widget _card(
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
    final remaining = r.remaining(now);
    final expired = !r.isActionableAt(now);
    final urgent = !expired && remaining < const Duration(minutes: 1);
    final fingerprint = r.fingerprint;
    final captured = ApproveBlock.capturedOf(context);
    final canApprove =
        !expired && fingerprint != null && !isLoading && !captured;
    final secondary =
        theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    final window = kAuthRequestActionableWindow.inMilliseconds;

    final timing = Column(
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
            CountdownRing(
              fraction: expired ? 0 : remaining.inMilliseconds / window,
            ),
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
                    color: expired || urgent ? cs.error : cs.onSurfaceVariant,
                    fontWeight: expired || urgent ? tokens.text.semibold : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );

    // The address in its trust frame (green: approved here before, red:
    // denied, grey: never seen), with the status in words.
    final ipFrame = MergeSemantics(
      child: Semantics(
        identifier: 'text_request_ip',
        container: true,
        child: Container(
          key: const ValueKey('verify_ip_frame'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: ShapeDecoration(
            shape: tokens.shapes.rounded(
              tokens.shapes.control,
              side: BorderSide(
                color: trustFrameColor(ipTrust, cs, tokens.palette,
                    highContrast: MediaQuery.highContrastOf(context)),
                width: AuthRequestCard.trustFrameWidth,
              ),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.public, size: 18, color: cs.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    r.requestIpAddress,
                    style: theme.textTheme.bodyMedium,
                    textDirection: TextDirection.ltr,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (ipTrust != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                    child: TrustStatus(trusted: ipTrust!),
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
          Text(
            l.fingerprintLabel,
            style: theme.textTheme.labelLarge
                ?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          // 24 pt where the pane is roomy, 22 pt in the Duo's panes.
          FingerprintPhrase.hero(
            phrase: fingerprint,
            fontSize: paneWidth >= 520 ? tokens.text.code : tokens.text.title2,
          ),
        ],
      );
    }

    Widget info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(context, r, timing),
        if (stacked) ...[
          const SizedBox(height: 12),
          phrase,
          const SizedBox(height: 12),
          ipFrame,
        ] else ...[
          const SizedBox(height: 14),
          ipFrame,
          const SizedBox(height: 18),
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

    return Semantics(
      identifier: 'verify_pane',
      container: true,
      explicitChildNodes: true,
      child: ConstrainedBox(
        // At least [fillHeight] tall (0 = as tall as the content): the
        // column then spreads its two parts, the request on top and the
        // buttons at the foot. Taller content scrolls as before.
        constraints: BoxConstraints(minHeight: fillHeight),
        child: ContentCard(
          margin: _cardMargin,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              info,
              if (showDecision)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: DecisionButtons(
                    children: requestDecisionButtons(
                      l: l,
                      cs: cs,
                      isLoading: isLoading,
                      canApprove: canApprove,
                      onDeny: onDeny,
                      onApprove: onApprove,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _goneCard(BuildContext context, AuthRequest r) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final answered = outcome;
    return Semantics(
      identifier: 'verify_gone',
      container: true,
      child: ContentCard(
        margin: _cardMargin,
        padding: const EdgeInsets.all(20),
        child: Column(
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
    final color = approved
        ? AppTokens.of(context).palette.success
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
              child: DecisionButtons(
                children: requestDecisionButtons(
                  l: l,
                  cs: cs,
                  isLoading: isLoading,
                  canApprove: live.isActionableAt(now) &&
                      live.fingerprint != null &&
                      !isLoading &&
                      !ApproveBlock.capturedOf(context),
                  onDeny: onDeny,
                  onApprove: onApprove,
                ),
              ),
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
