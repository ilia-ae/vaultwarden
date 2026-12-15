import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../glass.dart';
import '../l10n/app_localizations.dart';
import '../models/auth_request.dart';
import '../theme/app_tokens.dart';
import 'control_id.dart';
import 'decision_guard.dart';
import 'device_icon.dart';
import 'fingerprint_phrase.dart';

/// "12 s ago" / "3 min ago" / … for a request's [age].
String requestAgeText(AppLocalizations l, Duration age) {
  if (age.inSeconds < 60) return l.secondsAgo(age.inSeconds.clamp(0, 59));
  if (age.inMinutes < 60) return l.minutesAgo(age.inMinutes);
  if (age.inHours < 24) return l.hoursAgo(age.inHours);
  return l.daysAgo(age.inDays);
}

/// `m:ss` for a countdown (never negative).
String formatCountdown(Duration d) {
  final seconds = d.isNegative ? 0 : d.inSeconds;
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Approve is unavailable below this widget while the screen is being
/// recorded, mirrored (iPhone Mirroring, AirPlay) or captured otherwise
/// (plan DUO-66): whoever watches the copy must not see a sign-in being
/// approved, and an approval from a mirrored screen may come from the very
/// Mac that asks to sign in. Deny keeps working.
///
/// Put by the requests screen around its content from the privacy
/// channel's `CaptureChanged`; without one nothing is blocked.
class ApproveBlock extends InheritedWidget {
  const ApproveBlock({
    super.key,
    required this.captured,
    required super.child,
  });

  /// The screen is being captured.
  final bool captured;

  /// Whether Approve is blocked for [context] (false without an
  /// [ApproveBlock] above it).
  static bool capturedOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ApproveBlock>()?.captured ??
      false;

  @override
  bool updateShouldNotify(ApproveBlock oldWidget) =>
      captured != oldWidget.captured;
}

/// Why Approve is unavailable during screen capture ([ApproveBlock]).
/// Neutral: it states a condition, not an error.
class CaptureBlockedNotice extends StatelessWidget {
  const CaptureBlockedNotice({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        identifier: 'text_approve_blocked_capture',
        container: true,
        child: RequestNotice(
          icon: Icons.screen_share_outlined,
          text: AppLocalizations.of(context)!.approveBlockedCaptured,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      );
}

/// One pending "Login with device" request.
///
/// * Countdown of the 5-minute window on the server clock (F5): red under a
///   minute; once expired the card says so and Approve is disabled.
/// * No fingerprint phrase (malformed key) → "cannot verify", Approve
///   disabled (A1).
/// * Trust frame from local history plus a text/Semantics status line
///   ("Known IP" / "Denied IP", A7).
class AuthRequestCard extends StatefulWidget {
  final AuthRequest request;
  final VoidCallback onApprove;
  final VoidCallback onDeny;
  final bool isLoading;

  /// IP trust from history: true=previously approved, false=previously denied, null=unknown.
  final bool? ipTrust;

  /// Local clock (tests pass a fixed one); the request applies the server
  /// clock offset itself.
  final DateTime Function()? clock;

  const AuthRequestCard({
    super.key,
    required this.request,
    required this.onApprove,
    required this.onDeny,
    this.isLoading = false,
    this.ipTrust,
    this.clock,
  });

  /// Width of the trust frame (1.5 before: it outshouted the content).
  static const double trustFrameWidth = 1;

  /// Opacity of the green/red trust frame.
  static const double trustFrameAlpha = 0.5;

  @override
  State<AuthRequestCard> createState() => _AuthRequestCardState();
}

/// The card's trust frame colour for [ipTrust] (see [AuthRequestCard]):
/// green ([AppPalette.success]) for a previously approved IP, red for a
/// denied one, grey for an unknown one — all toned down
/// ([AppPalette.trustFrameAlpha]), except under Increase Contrast
/// ([highContrast], DUO-33), where the frame is drawn at full strength.
Color trustFrameColor(bool? ipTrust, ColorScheme cs, AppPalette palette,
        {bool highContrast = false}) =>
    switch (ipTrust) {
      true => palette.success
          .withValues(alpha: highContrast ? 1 : palette.trustFrameAlpha),
      false =>
        cs.error.withValues(alpha: highContrast ? 1 : palette.trustFrameAlpha),
      null => highContrast
          ? cs.outline
          : cs.outlineVariant.withValues(alpha: palette.unknownTrustAlpha),
    };

class _AuthRequestCardState extends State<AuthRequestCard> {
  Timer? _ticker;

  /// A card the list reuses for ANOTHER request (one was added or removed
  /// above it) takes no decision taps for [kDecisionGuard]: a tap aimed at
  /// the old request must not answer the new one (DUO-23).
  final _guard = DecisionGuard();

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant AuthRequestCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request.id != widget.request.id) _guard.disarm();
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _guard.dispose();
    super.dispose();
  }

  /// Ticks every second while the request can still be answered.
  void _syncTicker() {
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
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final request = widget.request;
    final ipTrust = widget.ipTrust;
    final now = _now();

    final remaining = request.remaining(now);
    final expired = !request.isActionableAt(now);
    final urgent = !expired && remaining < const Duration(minutes: 1);
    final fingerprint = request.fingerprint;
    final captured = ApproveBlock.capturedOf(context);
    final canApprove =
        !expired && fingerprint != null && !widget.isLoading && !captured;

    // Trust frame replaces the old inline badge: previously-approved IP = green,
    // previously-denied = red, never-seen = grey. Toned down (thin, half
    // alpha) so the request and the decision lead, not the frame; the status
    // line below says the same in words.
    final tokens = AppTokens.of(context);
    final Color trustBorder = trustFrameColor(ipTrust, cs, tokens.palette,
        highContrast: MediaQuery.highContrastOf(context));

    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: cs.onSurfaceVariant,
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header: device (left) + timing (right). The timing takes at
        // most half the row: with large text it wraps instead of pushing
        // the row over the card's edge.
        LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DeviceIcon(
                deviceName: request.requestDeviceType,
                typeValue: request.requestDeviceTypeValue,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    request.requestDeviceType,
                    style: theme.textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (request.hasCreationDate)
                      Text(
                        requestAgeText(l, request.age(now)),
                        style: secondary,
                        textAlign: TextAlign.end,
                      ),
                    Semantics(
                      identifier: 'text_request_countdown',
                      child: Text(
                        expired
                            ? l.requestExpired
                            : l.requestTimeLeft(formatCountdown(remaining)),
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: expired || urgent
                              ? cs.error
                              : cs.onSurfaceVariant,
                          fontWeight:
                              expired || urgent ? tokens.text.semibold : null,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // IP on its own line so long IPv6 addresses aren't squeezed, plus
        // the trust status in words (A7) — the frame colour alone is not
        // accessible. Merged: since Flutter 3.50 the status's own id makes
        // it a separate node, which would split the line in two.
        MergeSemantics(
          child: Semantics(
            identifier: 'text_request_ip',
            container: true,
            child: LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.public, size: 16, color: cs.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      request.requestIpAddress,
                      style: secondary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (ipTrust != null) ...[
                    const SizedBox(width: 8),
                    // At most half the row, wrapping under large text.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
                      child: TrustStatus(trusted: ipTrust),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Fingerprint phrase (look unchanged; now the SDK algorithm, F3).
        if (fingerprint != null) ...[
          Text(
            tokens.text.labelText(l.fingerprintLabel),
            semanticsLabel: AppTypography.spoken(
                l.fingerprintLabel, tokens.text.labelText(l.fingerprintLabel)),
            style: tokens.text.label(theme.textTheme.labelSmall
                ?.copyWith(color: cs.onSurfaceVariant)),
          ),
          const SizedBox(height: 6),
          FingerprintPhrase(phrase: fingerprint),
          const SizedBox(height: 16),
        ] else ...[
          Semantics(
            identifier: 'text_fingerprint_unavailable',
            child: RequestNotice(
              icon: Icons.gpp_bad_outlined,
              text: l.fingerprintUnavailable,
              color: cs.error,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (expired) ...[
          RequestNotice(
            icon: Icons.timer_off_outlined,
            text: l.requestExpiredHint,
            color: cs.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
        ],
        if (captured && !expired && fingerprint != null) ...[
          const CaptureBlockedNotice(),
          const SizedBox(height: 12),
        ],
        // Deny + Approve: side by side at the end of the card, or stacked
        // full width when large text leaves no room for both (no
        // overflow at 2x on a 320-pt phone). Approve is the only accent.
        decisionFocusGroup(DecisionButtons(
          stack: tokens.components.stackDecision,
          children: requestDecisionButtons(
            l: l,
            cs: cs,
            tonalDeny: tokens.components.stackDecision,
            height: tokens.components.stackDecision
                ? tokens.density.paneButtonHeight
                : null,
            isLoading: widget.isLoading,
            canApprove: canApprove,
            onDeny: () {
              if (_guard.armed) widget.onDeny();
            },
            onApprove: () {
              if (_guard.armed) widget.onApprove();
            },
          ),
        )),
      ],
    );
    if (tokens.components.requestList == RequestListLayout.table) {
      // A table style on a phone: a compact row between hairlines, its
      // trust in the frame's colour along the start edge.
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: tokens.palette.hairline)),
        ),
        child: Container(
          padding: const EdgeInsetsDirectional.only(start: 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: trustBorder, width: 2),
            ),
          ),
          child: content,
        ),
      );
    }
    return ContentCard(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      borderColor: trustBorder,
      borderWidth: AuthRequestCard.trustFrameWidth,
      child: content,
    );
  }
}

/// Deny and Approve for a [DecisionButtons] row, with their Maestro ids.
/// [canApprove] = the request can still be approved (live, verifiable, not
/// already being answered); Deny only waits for [isLoading]. [height] and
/// [labelStyle] make them roomier (the foot of a tinted Verify pane).
/// [asks]: the answers to "Is this you?" ("Yes, approve" / "No, deny",
/// [AppComponents.askCopy]) instead of the plain verbs.
List<Widget> requestDecisionButtons({
  required AppLocalizations l,
  required ColorScheme cs,
  required bool isLoading,
  required bool canApprove,
  required VoidCallback onDeny,
  required VoidCallback onApprove,
  double? height,
  TextStyle? labelStyle,
  bool tonalDeny = false,
  bool asks = false,
}) =>
    [
      // ControlId: the id lands on the button's own node (its
      // frame, label and tap), not on a screen-sized iOS container.
      ControlId(
        'btn_deny',
        sortKey: const OrdinalSortKey(0, name: kDecisionOrder),
        child: FocusTraversalOrder(
          order: const NumericFocusOrder(0),
          child: Pressable(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: Size(48, height ?? 48),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                textStyle: labelStyle,
                // Neutral: the decision's accent belongs to Approve.
                foregroundColor: cs.onSurface,
                // A soft filled capsule under Approve ([tonalDeny]).
                backgroundColor: tonalDeny ? cs.surfaceContainerHighest : null,
                side: tonalDeny ? BorderSide.none : null,
              ),
              onPressed: isLoading ? null : onDeny,
              child:
                  Text(asks ? l.denyNo : l.deny, textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
      ControlId(
        'btn_approve',
        sortKey: const OrdinalSortKey(1, name: kDecisionOrder),
        child: FocusTraversalOrder(
          order: const NumericFocusOrder(1),
          child: Pressable(
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: Size(48, height ?? 48),
                padding: const EdgeInsets.symmetric(horizontal: 28),
                textStyle: labelStyle,
                // The accent: filled buttons are neutral by default
                // (appTheme), Approve alone is blue.
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
              ),
              onPressed: canApprove ? onApprove : null,
              child: isLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(asks ? l.approveYes : l.approve,
                      textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
    ];

/// The sort-key name that keeps Deny before Approve for screen readers
/// wherever [DecisionButtons] draws them.
const String kDecisionOrder = 'decision';

/// "Known IP" / "Denied IP" next to the address (A7).
class TrustStatus extends StatelessWidget {
  const TrustStatus({super.key, required this.trusted, this.chip = false});

  final bool trusted;

  /// In the Verify pane's trust chip: the words alone, a size larger (the
  /// chip's shield is the icon).
  final bool chip;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    // The text-safe green ([AppPalette.successText]): system green is
    // 2.2:1 on a white card.
    final color =
        trusted ? tokens.palette.successText : theme.colorScheme.error;
    if (chip) {
      // The text-safe green (≥ 4.5:1 on the light pane too).
      final ok = trusted ? tokens.palette.pinOkText : color;
      return Semantics(
        identifier: 'text_ip_trust',
        child: Text(
          trusted ? l.ipTrusted : l.ipDenied,
          textAlign: TextAlign.end,
          style: theme.textTheme.bodySmall?.copyWith(
            color: ok,
            fontSize: tokens.text.footnote,
            fontWeight: tokens.text.semibold,
          ),
        ),
      );
    }
    return Semantics(
      identifier: 'text_ip_trust',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            trusted ? Icons.verified_outlined : Icons.block,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              trusted ? l.ipTrusted : l.ipDenied,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: tokens.text.semibold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A tinted notice inside a request (expired, cannot verify, no longer
/// pending).
class RequestNotice extends StatelessWidget {
  const RequestNotice({
    super.key,
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    return Container(
      width: double.infinity,
      padding: tokens.density.noticePadding,
      decoration: ShapeDecoration(
        color: color.withValues(alpha: tokens.palette.noticeTintAlpha),
        shape: tokens.shapes.rounded(tokens.shapes.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// The decision buttons (Deny, Approve). Side by side at the end of the
/// card when both fit at their natural width; otherwise — large text on a
/// narrow phone — stacked, each the full width of the card, in the same
/// order. A style that always stacks ([stack], Daylight) draws Approve on
/// top. Mirrors in RTL. The buttons keep their own 48-pt minimum size in
/// both layouts.
///
/// The reading and focus order is Deny, then Approve, in every layout —
/// also where Approve is drawn first: the buttons form one semantics
/// container ([RenderDecisionButtons] is a semantics boundary) and carry
/// ordinal sort keys ([kDecisionOrder]) and numeric focus orders
/// ([requestDecisionButtons]); wrap the row in [decisionFocusGroup] so
/// keyboard focus follows them too.
class DecisionButtons extends MultiChildRenderObjectWidget {
  const DecisionButtons({
    super.key,
    this.flex,
    this.stack = false,
    required super.children,
  });

  /// Always one under the other, full width, the LAST child (Approve) on
  /// top ([AppComponents.stackDecision]); false = side by side while they
  /// fit.
  final bool stack;

  /// Side by side, the buttons share the whole width in these proportions
  /// (one per button; never narrower than their natural width) instead of
  /// sitting at their natural widths at the end. Null = natural widths.
  final List<double>? flex;

  @override
  RenderDecisionButtons createRenderObject(BuildContext context) =>
      RenderDecisionButtons(
        textDirection: Directionality.of(context),
        flex: flex,
        stack: stack,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDecisionButtons renderObject,
  ) =>
      renderObject
        ..textDirection = Directionality.of(context)
        ..flex = flex
        ..stack = stack;
}

class _DecisionButtonsParentData extends ContainerBoxParentData<RenderBox> {}

/// Render object of the card's decision buttons (public for tests: its
/// [stacked] says which layout was used).
class RenderDecisionButtons extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DecisionButtonsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DecisionButtonsParentData> {
  RenderDecisionButtons({
    required TextDirection textDirection,
    List<double>? flex,
    bool stack = false,
  })  : _textDirection = textDirection,
        _flex = flex,
        _stack = stack;

  bool _stack;
  set stack(bool value) {
    if (value == _stack) return;
    _stack = value;
    markNeedsLayout();
  }

  List<double>? _flex;
  set flex(List<double>? value) {
    if (listEquals(value, _flex)) return;
    _flex = value;
    markNeedsLayout();
  }

  /// Gap between the buttons in a row, and between stacked buttons.
  static const double spacing = 12;
  static const double runSpacing = 8;

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  /// Whether the last layout stacked the buttons.
  bool get stacked => _stacked;
  bool _stacked = false;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DecisionButtonsParentData) {
      child.parentData = _DecisionButtonsParentData();
    }
  }

  List<RenderBox> get _buttons {
    final list = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  /// Width of the buttons side by side at their natural widths.
  double get _rowWidth {
    final buttons = _buttons;
    if (buttons.isEmpty) return 0;
    var width = spacing * (buttons.length - 1);
    for (final b in buttons) {
      width += b.getMaxIntrinsicWidth(double.infinity);
    }
    return width;
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var width = 0.0;
    for (final b in _buttons) {
      width = math.max(width, b.getMinIntrinsicWidth(double.infinity));
    }
    return width;
  }

  @override
  double computeMaxIntrinsicWidth(double height) => _rowWidth;

  double _intrinsicHeight(double width, double Function(RenderBox) of) {
    final buttons = _buttons;
    if (buttons.isEmpty) return 0;
    if (!_stack && _rowWidth <= width) return buttons.map(of).reduce(math.max);
    return buttons.map(of).reduce((a, b) => a + b) +
        runSpacing * (buttons.length - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (b) => b.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (b) => b.getMaxIntrinsicHeight(width));

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final buttons = _buttons;
    if (buttons.isEmpty) return constraints.smallest;
    Size lay(RenderBox b, BoxConstraints c) {
      if (dry) return b.getDryLayout(c);
      b.layout(c, parentUsesSize: true);
      return b.size;
    }

    void place(RenderBox b, Offset offset) {
      if (!dry) (b.parentData! as _DecisionButtonsParentData).offset = offset;
    }

    final maxWidth = constraints.maxWidth;
    final rowWidth = _rowWidth;
    final rtl = _textDirection == TextDirection.rtl;
    final flex = _flex;
    if (!_stack &&
        rowWidth <= maxWidth &&
        flex != null &&
        flex.length == buttons.length &&
        constraints.hasBoundedWidth) {
      if (!dry) _stacked = false;
      // The whole width in [flex] proportions; when a share is narrower
      // than its button, natural widths plus an equal part of the rest.
      final free = maxWidth - spacing * (buttons.length - 1);
      final total = flex.fold<double>(0, (a, b) => a + b);
      final natural = [
        for (final b in buttons) b.getMaxIntrinsicWidth(double.infinity),
      ];
      var widths = [for (final f in flex) free * f / total];
      if ([for (var i = 0; i < widths.length; i++) widths[i] < natural[i]]
          .any((short) => short)) {
        final extra = (maxWidth - rowWidth) / buttons.length;
        widths = [for (final w in natural) w + extra];
      }
      final sizes = [
        for (var i = 0; i < buttons.length; i++)
          lay(buttons[i], BoxConstraints.tightFor(width: widths[i])),
      ];
      final height = sizes.map((s) => s.height).reduce(math.max);
      var x = 0.0;
      for (var i = 0; i < buttons.length; i++) {
        final s = sizes[i];
        final left = rtl ? maxWidth - x - s.width : x;
        place(buttons[i], Offset(left, (height - s.height) / 2));
        x += s.width + spacing;
      }
      return constraints.constrain(Size(maxWidth, height));
    }
    if (!_stack && rowWidth <= maxWidth) {
      if (!dry) _stacked = false;
      final loose = BoxConstraints(maxWidth: maxWidth);
      final sizes = [for (final b in buttons) lay(b, loose)];
      final height = sizes.map((s) => s.height).reduce(math.max);
      final width = constraints.hasBoundedWidth ? maxWidth : rowWidth;
      // At the end of the line: right in LTR, left in RTL.
      var x = width - rowWidth;
      for (var i = 0; i < buttons.length; i++) {
        final s = sizes[i];
        final left = rtl ? width - x - s.width : x;
        place(buttons[i], Offset(left, (height - s.height) / 2));
        x += s.width + spacing;
      }
      return constraints.constrain(Size(width, height));
    }

    if (!dry) _stacked = true;
    final full = BoxConstraints.tightFor(width: maxWidth);
    var y = 0.0;
    for (final b in _stack ? buttons.reversed : buttons) {
      final s = lay(b, full);
      place(b, Offset(0, y));
      y += s.height + runSpacing;
    }
    return constraints.constrain(Size(maxWidth, y - runSpacing));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  /// One container for the two buttons, so their sort keys order them
  /// against each other (Deny first) whatever their drawn positions.
  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..explicitChildNodes = true;
  }
}

/// [buttons] (a [DecisionButtons]) in a focus group that follows their
/// numeric focus order: Deny, then Approve, whatever the layout.
Widget decisionFocusGroup(Widget buttons) => FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: buttons,
    );
