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
  final bool stand;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final value = dimmed ? c.label2 : c.label;
    if (stand) {
      Widget cell(AppGlyph g, String text, {bool mono = false, String? label}) =>
          Expanded(
            child: Semantics(
              label: label == null ? text : '$label, $text',
              excludeSemantics: true,
              child: Container(
                height: DsSize.cellStand,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                    color: c.control,
                    borderRadius: const BorderRadius.all(DsRadius.cellStand)),
                child: Row(children: [
                  Glyph(g, size: 16, color: c.label2),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: mono ? TextDirection.ltr : null,
                        style: (mono ? ds.text.monoDataRow : ds.text.footnoteStrong)
                            .copyWith(color: value)),
                  ),
                ]),
              ),
            ),
          );
      return Row(children: [
        cell(AppGlyph.laptopcomputer, device, label: deviceLabel),
        const SizedBox(width: 9),
        cell(AppGlyph.network, ip, mono: true, label: networkLabel),
        if (history != null) ...[
          const SizedBox(width: 9),
          cell(historyGlyph, history!),
        ],
      ]);
    }
    Widget cell(String label, String text, {bool mono = false}) => Expanded(
          child: Semantics(
            label: '$label, $text',
            excludeSemantics: true,
            child: Container(
              constraints: const BoxConstraints(minHeight: DsSize.cell),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: c.control, borderRadius: DsRadius.wellAll),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: ds.text.footnote.copyWith(color: c.label2)),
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
      cell(deviceLabel, device),
      const SizedBox(width: 8),
      cell(networkLabel, ip, mono: true),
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
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        hint,
        _Capsule(
          label: copy.backToRequests,
          fill: c.control,
          pressed: c.controlPressed,
          fg: c.label,
          onTap: onBack,
          identifier: 'btn_back_to_requests',
        ),
      ]);
    }

    final denyLive = state != DockState.approving;
    final deny = _Capsule(
      label: copy.deny,
      fill: c.control,
      pressed: c.controlPressed,
      fg: c.label,
      onTap: denyLive ? onDeny : null,
      dimmed: !denyLive,
      identifier: 'btn_deny',
    );

    final Widget approve = switch (state) {
      DockState.captured => Semantics(
          identifier: 'text_approve_blocked_capture',
          label: copy.offWhileShared,
          excludeSemantics: true,
          child: Container(
            height: DsSize.button,
            decoration: BoxDecoration(color: c.control, borderRadius: DsRadius.capsule(DsSize.button)),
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
        ),
      DockState.locked || DockState.lockedOut => _Capsule(
          label: copy.approve,
          fill: c.control,
          pressed: c.control,
          fg: c.label2,
          onTap: null,
          identifier: 'btn_approve',
        ),
      DockState.arming => _ArmingApprove(
          label: copy.approve,
          glyph: approveGlyph,
          progress: arming,
          semanticsLabel: copy.approveA11y,
        ),
      _ => _Capsule(
          label: switch (state) {
            DockState.touchIdPending => copy.touchIdPending,
            DockState.approving => copy.approving,
            DockState.failed => copy.tryAgain,
            _ => copy.approve,
          },
          semanticsLabel: state == DockState.ready || state == DockState.biometricFailed
              ? copy.approveA11y
              : null,
          glyph: state == DockState.failed ? null : approveGlyph,
          busy: state == DockState.approving,
          fill: c.approve,
          pressed: c.approvePressed,
          fg: c.onApprove,
          onTap: state == DockState.ready ||
                  state == DockState.failed ||
                  state == DockState.biometricFailed
              ? onApprove
              : null,
          keepFill: true,
          identifier: 'btn_approve',
        ),
    };

    final buttons = ax
        ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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

/// A 50-tall dock capsule.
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
    this.semanticsLabel,
    this.identifier,
  });

  final String label;
  final Color fill, pressed, fg;
  final VoidCallback? onTap;
  final AppGlyph? glyph;
  final bool busy;
  final bool dimmed;

  /// Keep the fill when not tappable (Touch ID…, Approving…).
  final bool keepFill;
  final String? semanticsLabel;
  final String? identifier;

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
      Flexible(
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ds.text.headline.copyWith(color: fg)),
      ),
    ]);
    final visual = SizedBox(
      height: DsSize.button,
      child: Center(child: content),
    );
    Widget button = Pressable(
      onTap: onTap,
      color: fill,
      pressedColor: pressed,
      borderRadius: DsRadius.capsule(DsSize.button),
      semanticLabel: semanticsLabel ?? label,
      excludeChildSemantics: true,
      child: visual,
    );
    if (dimmed) button = Opacity(opacity: Ds.disabledOpacity, child: button);
    if (identifier == null) return button;
    return Semantics(identifier: identifier, child: MergeSemantics(child: button));
  }
}

/// Approve while the decision guard arms: `approve` sweeps from the
/// leading edge over `approveTrack`; taps are ignored (§5.8, §3.8).
class _ArmingApprove extends StatelessWidget {
  const _ArmingApprove({
    required this.label,
    required this.glyph,
    required this.progress,
    required this.semanticsLabel,
  });

  final String label;
  final AppGlyph? glyph;
  final Animation<double>? progress;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    final c = ds.colors;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Widget fillFor(double t) {
      final f = reduce ? (t < 1 ? 0.4 : 1.0) : t;
      return Align(
        alignment: rtl ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: f.clamp(0.0, 1.0),
          heightFactor: 1,
          child: ColoredBox(color: c.approve),
        ),
      );
    }

    return Semantics(
      identifier: 'btn_approve',
      button: true,
      enabled: false,
      label: semanticsLabel,
      excludeSemantics: true,
      child: ClipRRect(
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
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          ds.text.headline.copyWith(color: ds.armingLabel)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
