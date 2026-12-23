// Evidence cells and the decision dock (DESIGN.md §5.7, §5.8). Approve lives
// only here: trailing (right in LTR, left in RTL), never first focus, never
// the Return-key default, one `approve` fill per view.
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../theme/ds.dart';
import 'surface.dart';

/// Device | Network (§5.7); three one-line cells on Stand / Desk.
class EvidenceCells extends StatelessWidget {
  const EvidenceCells({
    super.key,
    required this.deviceLabel,
    required this.device,
    required this.networkLabel,
    required this.ip,
    this.history,
    this.historyGlyph = AppGlyph.clock,
    this.historyTone,
    this.deviceGlyph = AppGlyph.laptopcomputer,
    this.stand = false,
    this.dimmed = false,
  });

  final String deviceLabel;
  final String device;
  final String networkLabel;
  final String ip;

  /// Stand only: "No approvals yet" / "6 approvals" / "1 denied".
  final String? history;
  final AppGlyph historyGlyph;

  /// The third cell's glyph colour (`label2` when null; `caution` / `danger`
  /// for a History entry's signal at the time).
  final Color? historyTone;

  /// The device cell's glyph on Stand / Desk (`deviceGlyph` of the request:
  /// laptop, desktop or phone).
  final AppGlyph deviceGlyph;
  final bool stand;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final value = dimmed ? c.label2 : c.label;
    if (stand) {
      // One line, 36 tall (§5.7). A value wider than its cell (an IPv6
      // address) is drawn whole, a little smaller — never cut.
      Widget cell(AppGlyph g, String text,
              {bool mono = false, String? label, Color? tone}) =>
          Expanded(
            child: Semantics(
              label: label == null ? text : '$label, $text',
              excludeSemantics: true,
              child: Container(
                constraints: const BoxConstraints(minHeight: DsSize.cellStand),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: const BorderRadius.all(DsRadius.cellStand)),
                child: Row(children: [
                  Glyph(g, size: 16, color: tone ?? c.label2),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(text,
                          maxLines: 1,
                          softWrap: false,
                          textDirection: mono ? TextDirection.ltr : null,
                          style: (mono
                                  ? ds.text.monoDataRow
                                  : ds.text.footnoteStrong)
                              .copyWith(color: value)),
                    ),
                  ),
                ]),
              ),
            ),
          );
      return Row(children: [
        cell(deviceGlyph, device, label: deviceLabel),
        const SizedBox(width: 9),
        cell(AppGlyph.network, ip, mono: true, label: networkLabel),
        if (history != null) ...[
          const SizedBox(width: 9),
          cell(historyGlyph, history!, tone: historyTone),
        ],
      ]);
    }
    Widget cell(String label, String text, AppGlyph glyph,
            {bool mono = false}) =>
        Expanded(
          child: Semantics(
            label: '$label, $text',
            excludeSemantics: true,
            child: Container(
              constraints: const BoxConstraints(minHeight: DsSize.cell),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                  color: c.control, borderRadius: DsRadius.wellAll),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The kind of evidence at a glance (§13 A10): the request's
                  // device, the network.
                  Row(children: [
                    Glyph(glyph, size: 14, color: c.label2),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ds.text.footnote.copyWith(color: c.label2)),
                    ),
                  ]),
                  const SizedBox(height: 2),
                  Text(text,
                      textDirection: mono ? TextDirection.ltr : null,
                      style: (mono ? ds.text.monoData : ds.text.subheadStrong)
                          .copyWith(color: value)),
                ],
              ),
            ),
          ),
        );
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      cell(deviceLabel, device, deviceGlyph),
      const SizedBox(width: 8),
      cell(networkLabel, ip, AppGlyph.network, mono: true),
    ]);
  }
}

/// The states of the decision dock (§5.8 table).
enum DockState {
  /// Approve live: glyph + "Approve".
  ready,

  /// 500 ms after any layout/selection/list/fold/theme/keyboard change:
  /// the sweep runs, taps are ignored.
  arming,

  /// Type-word pending: Approve is a grey slot.
  locked,

  /// Duo: waiting for Touch ID on the side button.
  touchIdPending,

  /// Spinner + "Approving…"; Deny disabled.
  approving,

  /// The request failed: "Try again", danger hint.
  failed,

  /// The biometric did not match: Approve again, danger hint.
  biometricFailed,

  /// Biometrics locked out: grey Approve, 2-line danger hint.
  lockedOut,

  /// The screen is shared or recorded: a note instead of Approve.
  captured,

  /// Approved / denied / vanished / expired: one "Back to requests".
  outcome,
}

/// Copy for one dock (resolved by the screen from l10n).
class DockCopy {
  const DockCopy({
    required this.hint,
    required this.deny,
    required this.approve,
    required this.approveA11y,
    this.touchIdPending = '',
    this.approving = '',
    this.tryAgain = '',
    this.offWhileShared = '',
    this.backToRequests = '',
  });

  /// The line above the buttons for this state (the screen picks it).
  final String hint;
  final String deny;

  /// "Approve", or "Approve with Touch ID" when the dock is ≥ 480 wide.
  final String approve;

  /// VoiceOver: "Approve with Touch ID" / "Approve with Face ID".
  final String approveA11y;
  final String touchIdPending;
  final String approving;
  final String tryAgain;
  final String offWhileShared;
  final String backToRequests;
}

/// Hint + Deny | Approve, pinned to the bottom of Verify.
class DecisionDock extends StatelessWidget {
  const DecisionDock({
    super.key,
    required this.state,
    required this.copy,
    required this.onDeny,
    required this.onApprove,
    this.onBack,
    this.arming,
    this.approveGlyph = AppGlyph.touchid,
    this.hintIsError = false,
  });

  final DockState state;
  final DockCopy copy;
  final VoidCallback? onDeny;
  final VoidCallback? onApprove;

  /// [DockState.outcome]: "Back to requests" (compact only).
  final VoidCallback? onBack;

  /// 0 → 1 progress of the arming sweep (the decision guard).
  final Animation<double>? arming;

  /// `touchid` on the Duo, `faceid` on the iPhone; null when Approve asks
  /// for no biometric (the setting is off).
  final AppGlyph? approveGlyph;

  /// The hint is a failure line (danger).
  final bool hintIsError;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final ax = MediaQuery.textScalerOf(context).scale(17) > 17 * 1.6;

    final hint = copy.hint.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              identifier: 'text_approve_caption',
              liveRegion: hintIsError,
              child: Text(
                copy.hint,
                textAlign: TextAlign.center,
                style: ds.text.footnote
                    .copyWith(color: hintIsError ? c.danger : c.label2),
              ),
            ),
          );

    if (state == DockState.outcome) {
      return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            hint,
            _Slot(
              identifier: 'btn_back_to_requests',
              label: copy.backToRequests,
              onTap: onBack,
              child: _Capsule(
                label: copy.backToRequests,
                fill: c.control,
                pressed: c.controlPressed,
                fg: c.label,
                onTap: onBack,
              ),
            ),
          ]);
    }

    final denyLive = state != DockState.approving;
    final deny = _Slot(
      key: const ValueKey('dock_deny'),
      identifier: 'btn_deny',
      label: copy.deny,
      onTap: denyLive ? onDeny : null,
      child: _Capsule(
        label: copy.deny,
        fill: c.control,
        pressed: c.controlPressed,
        fg: c.label,
        onTap: denyLive ? onDeny : null,
        dimmed: !denyLive,
      ),
    );

    final approveTap = state == DockState.ready ||
            state == DockState.failed ||
            state == DockState.biometricFailed
        ? onApprove
        : null;
    final Widget approveVisual = switch (state) {
      DockState.captured => Container(
          height: DsSize.button,
          decoration: BoxDecoration(
              color: c.control, borderRadius: DsRadius.capsule(DsSize.button)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Glyph(AppGlyph.rectangleSlash, size: 17, color: c.label2),
            const SizedBox(width: 8),
            Flexible(
              child: Text(copy.offWhileShared,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ds.text.subheadStrong.copyWith(color: c.label2)),
            ),
          ]),
        ),
      // Locked: a padlock says why it is grey, so it never reads as a
      // second Deny (§13 A10).
      DockState.locked || DockState.lockedOut => _Capsule(
          label: copy.approve,
          glyph: AppGlyph.lock,
          fill: c.control,
          pressed: c.control,
          fg: c.label2,
          onTap: null,
        ),
      DockState.arming => _ArmingApprove(
          label: copy.approve,
          glyph: approveGlyph,
          progress: arming,
        ),
      _ => _Capsule(
          label: switch (state) {
            DockState.touchIdPending => copy.touchIdPending,
            DockState.approving => copy.approving,
            DockState.failed => copy.tryAgain,
            _ => copy.approve,
          },
          glyph: state == DockState.failed ? null : approveGlyph,
          busy: state == DockState.approving,
          fill: c.approve,
          pressed: c.approvePressed,
          fg: c.onApprove,
          onTap: approveTap,
          keepFill: true,
        ),
    };
    // One slot, kept in place while Approve changes state (arming → ready
    // keeps a keyboard focus), carrying the semantics of what is in it.
    final captured = state == DockState.captured;
    final approve = _Slot(
      key: const ValueKey('dock_approve'),
      identifier: captured ? 'text_approve_blocked_capture' : 'btn_approve',
      label: switch (state) {
        DockState.captured => copy.offWhileShared,
        DockState.ready ||
        DockState.biometricFailed ||
        DockState.arming =>
          copy.approveA11y,
        DockState.touchIdPending => copy.touchIdPending,
        DockState.approving => copy.approving,
        DockState.failed => copy.tryAgain,
        _ => copy.approve,
      },
      button: !captured,
      onTap: approveTap,
      focusable: switch (state) {
        DockState.ready ||
        DockState.arming ||
        DockState.failed ||
        DockState.biometricFailed ||
        DockState.touchIdPending =>
          true,
        _ => false,
      },
      child: approveVisual,
    );

    final buttons = ax
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                deny,
                const SizedBox(height: 12),
                approve,
              ])
        : Row(children: [
            Expanded(child: deny),
            const SizedBox(width: 12),
            Expanded(child: approve),
          ]);

    return Semantics(
      identifier: 'verify_decision',
      container: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [hint, buttons],
      ),
    );
  }
}

/// A 50-tall dock capsule (the visual and the tap; its [_Slot] carries the
/// semantics).
class _Capsule extends StatelessWidget {
  const _Capsule({
    required this.label,
    required this.fill,
    required this.pressed,
    required this.fg,
    required this.onTap,
    this.glyph,
    this.busy = false,
    this.dimmed = false,
    this.keepFill = false,
  });

  final String label;
  final Color fill, pressed, fg;
  final VoidCallback? onTap;
  final AppGlyph? glyph;
  final bool busy;
  final bool dimmed;

  /// Keep the fill when not tappable (Touch ID…, Approving…).
  final bool keepFill;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final content = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy)
        SizedBox.square(
          dimension: 20,
          child: CupertinoActivityIndicator(color: fg, radius: 9),
        )
      else if (glyph != null)
        Glyph(glyph!, size: 20, color: fg),
      if (busy || glyph != null) const SizedBox(width: 8),
      // A label wider than the capsule (large text on a narrow phone) is
      // drawn whole, a little smaller — never cut.
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label,
              maxLines: 1,
              softWrap: false,
              style: ds.text.headline.copyWith(color: fg)),
        ),
      ),
    ]);
    Widget button = Pressable(
      onTap: onTap,
      color: fill,
      pressedColor: pressed,
      borderRadius: DsRadius.capsule(DsSize.button),
      semanticLabel: label,
      excludeChildSemantics: true,
      child: SizedBox(height: DsSize.button, child: Center(child: content)),
    );
    if (dimmed) button = Opacity(opacity: Ds.disabledOpacity, child: button);
    return button;
  }
}

/// One place of the dock: a single semantics node with the pipeline id,
/// the label, button and the tap on the control itself (not an empty
/// container above it, DUO-46), and a keyboard focus stop while it can be
/// reached (Tab: field → Deny → Approve). No key presses it: Return, Space
/// and Tab never decide (R2), and nothing is focused when Verify opens.
/// Screen readers and Full Keyboard Access act through the semantics tap.
/// Draws the `tint` focus ring (R5).
class _Slot extends StatefulWidget {
  const _Slot({
    super.key,
    required this.identifier,
    required this.label,
    required this.onTap,
    required this.child,
    this.button = true,
    bool? focusable,
  }) : focusable = focusable ?? onTap != null;

  final String identifier;
  final String label;
  final VoidCallback? onTap;
  final bool button;
  final bool focusable;
  final Widget child;

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> {
  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    Widget child = w.child;
    if (_ring && w.focusable) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: DsRadius.capsule(DsSize.button),
          border: Border.all(
              color: Ds.of(context).colors.tint, width: Ds.focusRing),
        ),
        child: child,
      );
    }
    child = Focus(
      canRequestFocus: w.focusable,
      skipTraversal: !w.focusable,
      includeSemantics: false,
      onFocusChange: (v) {
        final show = v &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional;
        if (mounted && show != _ring) setState(() => _ring = show);
      },
      child: child,
    );
    final live = w.onTap != null;
    return Semantics(
      container: true,
      identifier: w.identifier,
      button: w.button ? true : null,
      enabled: w.button ? live : null,
      label: w.label,
      onTap: live ? w.onTap : null,
      excludeSemantics: true,
      child: child,
    );
  }
}

/// Approve while the decision guard arms: `approve` sweeps from the
/// leading edge over `approveTrack`; taps are ignored (§5.8, §3.8).
class _ArmingApprove extends StatelessWidget {
  const _ArmingApprove({
    required this.label,
    required this.glyph,
    required this.progress,
  });

  final String label;
  final AppGlyph? glyph;
  final Animation<double>? progress;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Widget fillFor(double t) {
      // Reduce Motion: a static 40 % while the guard runs; the live Approve
      // (full fill) replaces this widget when it ends (§3.8).
      final f = reduce ? 0.4 : t;
      return Align(
        alignment: rtl ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: f.clamp(0.0, 1.0),
          heightFactor: 1,
          child: ColoredBox(color: c.approve),
        ),
      );
    }

    return ClipRRect(
      borderRadius: DsRadius.capsule(DsSize.button),
      child: SizedBox(
        height: DsSize.button,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: c.approveTrack),
          if (progress != null)
            AnimatedBuilder(
                animation: progress!,
                builder: (_, __) => fillFor(progress!.value))
          else
            fillFor(0.6),
          Center(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (glyph != null) ...[
                Glyph(glyph!, size: 20, color: ds.armingLabel),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      maxLines: 1,
                      softWrap: false,
                      style:
                          ds.text.headline.copyWith(color: ds.armingLabel)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
