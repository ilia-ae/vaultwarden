// Verify (DESIGN.md §5.9, §9.0): band → pace → question → account → label →
// wells → type-word field → Device | Network → hint → Deny | Approve. The
// same blocks in every frame; only sizes and the Stand split change.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart' show localeProvider;
import '../../l10n/app_localizations.dart';
import '../../models/auth_request.dart';
import '../../models/risk.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/verify_state.dart';
import '../../services/biometric_service.dart' show BiometricAlerts;
import '../../theme/ds.dart';
import '../../utils/error_formatter.dart';
import '../frame.dart';
import '../haptics.dart';
import '../home/decision_controller.dart';
import '../kit/decision.dart';
import '../kit/phrase.dart';
import '../kit/signal.dart';
import '../kit/tick.dart';
import 'request_view.dart';
import 'verify_inputs.dart';

/// Everything Verify needs from the shell.
class VerifyContext {
  const VerifyContext({
    required this.decisions,
    required this.inputs,
    required this.frame,
    required this.onBack,
    required this.onDenied,
    this.alsoWaiting,
  });

  final DecisionController decisions;
  final VerifyInputs inputs;
  final UiFrame frame;

  /// Back to Requests (compact "Back to requests", auto-return).
  final VoidCallback onBack;

  /// After a deny went through: the follow-up sheet.
  final void Function(AuthRequest request) onDenied;

  /// Stand / Desk: the "Also waiting" block of the decide zone.
  final Widget? alsoWaiting;
}

class VerifyView extends ConsumerStatefulWidget {
  const VerifyView({
    super.key,
    required this.requestId,
    required this.ctx,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
    this.dockBottom = 8,
    this.standSplit,
  });

  final String requestId;
  final VerifyContext ctx;

  /// The content's inset inside the page (band and pace bleed past it).
  final EdgeInsets contentPadding;
  final double dockBottom;

  /// Stand / Desk: the fold's y inside this view (read zone above, decide
  /// zone below).
  final ({double foldTop, double foldBottom})? standSplit;

  @override
  ConsumerState<VerifyView> createState() => _VerifyViewState();
}

class _VerifyViewState extends ConsumerState<VerifyView> {
  Timer? _autoReturn;
  bool _warned = false;
  RequestSignal? _openedSignal;

  VerifyContext get ctx => widget.ctx;
  String get id => widget.requestId;

  @override
  void initState() {
    super.initState();
    ctx.decisions.addListener(_onDecisions);
    ctx.inputs.addListener(_onInputs);
    ctx.inputs.focusFor(id).addListener(_onFocus);
  }

  @override
  void didUpdateWidget(VerifyView old) {
    super.didUpdateWidget(old);
    if (old.requestId != widget.requestId) {
      ctx.inputs.focusFor(old.requestId).removeListener(_onFocus);
      ctx.inputs.focusFor(id).addListener(_onFocus);
      _warned = false;
      _openedSignal = null;
      _autoReturn?.cancel();
    }
  }

  @override
  void dispose() {
    _autoReturn?.cancel();
    ctx.decisions.removeListener(_onDecisions);
    ctx.inputs.removeListener(_onInputs);
    ctx.inputs.focusFor(id).removeListener(_onFocus);
    super.dispose();
  }

  void _onDecisions() {
    if (!mounted) return;
    // Approved on a compact frame: back to Requests after 1.5 s (R9: the
    // only auto-return; Back works earlier).
    if (ctx.decisions.outcomeOf(id) == DecisionOutcome.approved &&
        ctx.frame.isCompact &&
        _autoReturn == null) {
      _autoReturn = Timer(DsMotion.autoReturn, () {
        if (mounted) ctx.onBack();
      });
    }
    setState(() {});
  }

  void _onInputs() {
    if (mounted) setState(() {});
  }

  void _onFocus() {
    // Keyboard show / hide moves the dock: re-arm (§5.9).
    ctx.decisions.disarm();
    if (mounted) setState(() {});
  }

  AuthRequest? _request() {
    final list = ref.watch(authRequestsProvider).valueOrNull ?? const [];
    for (final r in list) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) =>
      // The countdown moves while the request can still be answered.
      SecondTick(active: _request() != null, builder: _build);

  Widget _build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final pending = ref.watch(authRequestsProvider).valueOrNull ?? const [];
    final live = _request();
    final snapshot = live ?? ref.watch(lastSeenRequestsProvider)[id];
    final outcome = ctx.decisions.outcomeOf(id);
    if (snapshot == null) return ColoredBox(color: c.page);
    final history = ref.watch(historyProvider);
    final now = ref.watch(signalClockProvider)();
    final locale = ref.watch(localeProvider) ?? Localizations.localeOf(context);

    // The signal as it was when Verify opened (history changes once it is
    // answered; the band then shows the outcome anyway).
    final signal = _openedSignal ??= signalFor(snapshot, history);
    if (!_warned && live != null && signal.level == RiskLevel.deniedBefore) {
      _warned = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => Haptics.warning());
    }

    final gone = live == null && outcome == null;
    final index = pending.indexWhere((r) => r.id == id);
    final pace = live != null && pending.length >= 2;
    final accountAlert = ref.watch(accountAlertProvider);
    final words = phraseWords(snapshot.fingerprint);
    final needsWord = live != null &&
        words.length >= 2 &&
        needsTypeWord(
            signal: signal, pendingCount: pending.length, accountAlert: accountAlert);
    final n = needsWord
        ? ref.watch(wordIndexProvider).indexFor(id, wordCount: words.length)
        : null;
    final matched = n != null && ctx.inputs.matched(id);
    final kind = ref.watch(biometricKindProvider);
    final method = kind.label(l);
    final frame = ctx.frame;
    final stacked = frame.isStacked;
    final focus = ctx.inputs.focusFor(id);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final typing = n != null && focus.hasFocus && keyboard && frame.isCompact;

    // ── Band ──
    final left = live?.remaining(now);
    final BandLevel level;
    final String word, reason;
    if (outcome == DecisionOutcome.approved) {
      (level, word, reason) = (BandLevel.approved, l.bandApproved, l.bandApprovedReason);
    } else if (outcome == DecisionOutcome.denied) {
      (level, word, reason) = (
        BandLevel.denied,
        l.bandDenied,
        l.bandDeniedReason(deviceTitle(l, snapshot.requestDeviceType,
            snapshot.requestDeviceTypeValue))
      );
    } else if (gone) {
      (level, word, reason) = (BandLevel.gone, l.bandGone, l.bandGoneReason);
    } else {
      final copy = bandCopy(l, signal, now, locale);
      (level, word, reason) = (bandFor(signal.level), copy.word, copy.reason);
    }
    final band = SignalBand(
      key: ValueKey('band_$id'),
      level: level,
      word: word,
      reason: reason,
      left: live != null && outcome == null ? left : null,
      compact: typing,
      stand: stacked,
      padding: widget.contentPadding.left,
      settle: live != null &&
          (signal.level == RiskLevel.newIp || signal.level == RiskLevel.deniedBefore),
      semanticLabel: bandA11y(l, signal, word, reason,
          live != null && outcome == null ? left : null),
    );
    final paceStrip = pace && outcome == null
        ? PaceStrip(l.verifyPace(index + 1, pending.length),
            stand: stacked, padding: widget.contentPadding.left)
        : null;

    // ── Body blocks ──
    final session = ref.watch(sessionProvider).valueOrNull;
    final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final account = session == null ? '' : '${ltr(session.email)} · ${ltr(host)}';
    final record = outcome != null || gone;
    final device = deviceTitle(l, snapshot.requestDeviceType, snapshot.requestDeviceTypeValue);
    final question = Semantics(
      identifier: 'text_verify_question',
      header: true,
      child: Text(l.verifyQuestion,
          style: ds.text.title2.copyWith(color: record ? c.label2 : c.label)),
    );
    final accountLine = Text(account,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ds.text.subhead.copyWith(color: c.label2));
    final label = Text(
      n != null ? l.verifyCompareType(n) : l.verifyCompareAll,
      style: ds.text.footnoteStrong.copyWith(color: c.label2),
    );
    final wells = words.isEmpty
        ? Semantics(
            identifier: 'text_fingerprint_unavailable',
            child: Text(l.dockNoPhrase, style: ds.text.subheadStrong.copyWith(color: c.danger)),
          )
        : PhraseWells(
            words: words,
            maskedIndex: n == null || record ? null : n - 1,
            grid: stacked ? WellGrid.stand : WellGrid.compact,
            maxSize: frame.phraseSize,
            desk: frame == UiFrame.desk,
            typing: typing,
            dimmed: record,
            maskedHint: l.verifyOtherScreen,
            wordLabel: (k, w) => l.verifyWordA11y(k, w),
            maskedSemantics: (k) => l.verifyWordHiddenA11y(k),
          );
    final field = n == null || record
        ? null
        : TypeWordField(
            key: ValueKey('type_word_$id'),
            expected: words[n - 1],
            controller: ctx.inputs.textFor(id),
            focusNode: focus,
            onPage: !stacked,
            placeholder: l.verifyFieldPlaceholder(n),
            mismatchText: l.verifyMismatch(n),
            onMatchChanged: (m) {
              ctx.inputs.setMatched(id, m);
              ctx.decisions.disarm(); // the sweep, then Approve unlocks
            },
          );
    final trust = signal.trust;
    final cells = EvidenceCells(
      deviceLabel: l.verifyDevice,
      device: device,
      networkLabel: l.verifyNetwork,
      ip: ipText(snapshot),
      stand: stacked,
      dimmed: record,
      history: stacked
          ? (trust.denials > 0
              ? l.verifyDenialsCount(trust.denials)
              : trust.approvals > 0
                  ? l.verifyApprovalsCount(trust.approvals)
                  : l.verifyNoApprovals)
          : null,
    );

    // ── Dock ──
    final dock = _dock(l, live, outcome, gone, n, matched, method, kind, words.isEmpty);

    final pad = widget.contentPadding;
    final body = typing
        ? <Widget>[
            const SizedBox(height: 8),
            label,
            const SizedBox(height: 8),
            wells,
            if (field != null) ...[const SizedBox(height: 8), field],
            const SizedBox(height: 12),
            dock,
          ]
        : <Widget>[
            // §9.0: compact gaps 12/16 · 2 · 16 · 8 · 12; Stand 10 · 2 · 10 ·
            // 8 · 8; Desk 8 · 2 · 8 · 6 · 6 (the read zone ends above the
            // fold band).
            SizedBox(
                height: frame == UiFrame.desk
                    ? 8
                    : stacked
                        ? 10
                        : (paceStrip != null ? 12 : 16)),
            question,
            const SizedBox(height: 2),
            accountLine,
            SizedBox(height: frame == UiFrame.desk ? 8 : (stacked ? 10 : 16)),
            label,
            SizedBox(height: frame == UiFrame.desk ? 6 : 8),
            Opacity(opacity: gone ? Ds.snapshotOpacity : 1, child: wells),
            if (field != null && !stacked) ...[const SizedBox(height: 8), field],
            SizedBox(height: frame == UiFrame.desk ? 6 : (stacked ? 8 : 12)),
            Opacity(opacity: gone ? Ds.snapshotOpacity : 1, child: cells),
          ];

    if (stacked && widget.standSplit != null) {
      return _stand(c, band, paceStrip, body, field, dock);
    }

    return Semantics(
      identifier: gone ? 'verify_gone' : 'verify_pane',
      container: true,
      child: ColoredBox(
        color: c.page,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            band,
            if (paceStrip != null) paceStrip,
            Expanded(
              child: typing
                  ? Padding(
                      padding: pad,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: body),
                    )
                  : SingleChildScrollView(
                      padding: pad,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: body),
                    ),
            ),
            if (!typing)
              Padding(
                padding: EdgeInsets.fromLTRB(
                    pad.left, 8, pad.right, widget.dockBottom),
                child: dock,
              ),
          ],
        ),
      ),
    );
  }

  /// Stand / Desk: page on top (read zone), ground below (decide zone).
  Widget _stand(DsColors c, Widget band, Widget? pace, List<Widget> body,
      Widget? field, Widget dock) {
    final split = widget.standSplit!;
    final pad = widget.contentPadding;
    return Semantics(
      identifier: 'verify_pane',
      container: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: split.foldTop,
          child: ColoredBox(
            color: c.page,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              band,
              if (pace != null) pace,
              Expanded(
                child: SingleChildScrollView(
                  padding: pad,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
                ),
              ),
            ]),
          ),
        ),
        SizedBox(height: split.foldBottom - split.foldTop),
        Expanded(
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad.left, 4, pad.right, widget.dockBottom),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (field != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 44.5),
                  child: field,
                ),
              if (ctx.alsoWaiting != null) ...[
                const SizedBox(height: 24),
                Expanded(child: SingleChildScrollView(child: ctx.alsoWaiting!)),
              ] else
                const Spacer(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 44.5),
                child: dock,
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _dock(
    AppLocalizations l,
    AuthRequest? live,
    DecisionOutcome? outcome,
    bool gone,
    int? n,
    bool matched,
    String method,
    BiometricKind kind,
    bool noPhrase,
  ) {
    final d = ctx.decisions;
    final asks = d.asksBiometric;
    final wide = !ctx.frame.isCompact &&
        ctx.frame != UiFrame.spread; // ≥ 480 wide: Stand / Desk
    final approveLabel = asks && wide ? l.dockApproveWith(method) : l.dockApprove;
    final copyBase = DockCopy(
      hint: '',
      deny: l.dockDeny,
      approve: approveLabel,
      approveA11y: asks ? l.dockApproveWith(method) : l.dockApprove,
      touchIdPending: l.dockBiometricPending(method),
      approving: l.dockApproving,
      tryAgain: l.reqTryAgain,
      offWhileShared: l.dockOffWhileShared,
      backToRequests: l.dockBackToRequests,
    );
    DockCopy withHint(String h) => DockCopy(
          hint: h,
          deny: copyBase.deny,
          approve: copyBase.approve,
          approveA11y: copyBase.approveA11y,
          touchIdPending: copyBase.touchIdPending,
          approving: copyBase.approving,
          tryAgain: copyBase.tryAgain,
          offWhileShared: copyBase.offWhileShared,
          backToRequests: copyBase.backToRequests,
        );

    if (outcome != null || gone || live == null) {
      // Panes show nothing; compact gets "Back to requests" (§5.8).
      if (!ctx.frame.isCompact) return const SizedBox.shrink();
      return DecisionDock(
        state: DockState.outcome,
        copy: withHint(outcome == DecisionOutcome.approved ? l.dockReturning : ''),
        onDeny: null,
        onApprove: null,
        onBack: ctx.onBack,
      );
    }

    final failure = d.failureOf(id);
    final denyFailure = d.denyFailureOf(id);
    DockState state;
    var hint = l.dockHint;
    var error = false;
    if (d.captured) {
      state = DockState.captured;
      hint = l.dockCaptured;
    } else if (noPhrase) {
      state = DockState.locked;
      hint = l.dockNoPhrase;
      error = true;
    } else if (d.isApproving(id)) {
      state = DockState.approving;
    } else if (d.isTouchIdPending(id)) {
      state = DockState.touchIdPending;
      hint = kind == BiometricKind.touchId && ctx.frame != UiFrame.phone
          ? l.dockSideButton
          : l.dockConfirmPrompt(method);
    } else if (n != null && !matched) {
      state = DockState.locked;
      hint = l.dockLockedHint(n);
    } else if (!d.armed) {
      state = DockState.arming;
    } else if (failure != null) {
      error = true;
      switch (failure) {
        case ApproveFailure.request:
          state = DockState.failed;
          hint = l.dockFailed;
        case ApproveFailure.biometric:
          state = DockState.biometricFailed;
          hint = l.dockBiometricFailed(method);
        case ApproveFailure.lockedOut:
          state = DockState.lockedOut;
          hint = l.dockLockedOut(method);
        case ApproveFailure.unavailable:
          state = DockState.lockedOut;
          hint = l.dockUnavailable(method);
        case ApproveFailure.expired:
          state = DockState.lockedOut;
          hint = l.dockExpiredFail;
        case ApproveFailure.noPhrase:
          state = DockState.locked;
          hint = l.dockNoPhrase;
      }
    } else {
      state = DockState.ready;
    }
    if (denyFailure != null) {
      hint = denyFailure;
      error = true;
    }

    return DecisionDock(
      state: state,
      copy: withHint(hint),
      hintIsError: error,
      arming: d.arming,
      approveGlyph: asks ? kind.glyph : null,
      onDeny: () async {
        final ok = await d.deny(id, (e) => l.denyFailedMessage(formatError(e, l)));
        if (ok && mounted) ctx.onDenied(live);
      },
      onApprove: () => d.approve(
        id,
        ApprovePromptCopy(
          reason: l.approveBiometricReason,
          alerts: BiometricAlerts(lockedOut: l.biometricLockedOutAlert, ok: l.ok),
        ),
      ),
    );
  }
}
