// Verify (DESIGN.md §5.9, §9.0): band → pace → question → account → label →
// wells → type-word field → Device | Network → hint → Deny | Approve. The
// same blocks in every frame; only sizes and the Stand split change.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app.dart' show approveBiometricProvider, localeProvider;
import '../../l10n/app_localizations.dart';
import '../../models/auth_request.dart';
import '../../models/risk.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/verify_state.dart';
import '../../services/biometric_service.dart' show BiometricAlerts;
import '../../theme/ds.dart';
import '../frame.dart';
import '../haptics.dart';
import '../home/decision_controller.dart';
import '../kit/decision.dart';
import '../kit/motion.dart';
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
    this.cardTop = 8,
  });

  /// The signal card's distance from the top of the view (§13 A11: the
  /// spread's right page puts it on the line of the left page's title).
  final double cardTop;

  final String requestId;
  final VerifyContext ctx;

  /// The content's inset inside the page (band and pace bleed past it).
  final EdgeInsets contentPadding;

  /// The dock's distance above the bottom of the safe area (the view adds
  /// a bottom inset it still sees, the iPhone's home indicator, §4).
  final double dockBottom;

  /// Stand / Desk: the fold's y inside this view (read zone above, decide
  /// zone below).
  final ({double foldTop, double foldBottom})? standSplit;

  @override
  ConsumerState<VerifyView> createState() => _VerifyViewState();
}

class _VerifyViewState extends ConsumerState<VerifyView> {
  Timer? _autoReturn;

  /// The type-word field moves between layouts while it has the keyboard
  /// (compare-and-type, §5.9; Stand's read zone): moved, not rebuilt, so
  /// its text input connection, and with it the keyboard, stays open.
  final _fieldKey = GlobalKey(debugLabel: 'type_word_field');

  VerifyContext get ctx => widget.ctx;
  String get id => widget.requestId;

  @override
  void initState() {
    super.initState();
    ctx.decisions.addListener(_onDecisions);
    ctx.inputs.addListener(_onInputs);
    ctx.inputs.focusFor(id).addListener(_onFocus);
    // New buttons under the finger: a new selection, a view reused for
    // another request, a shell that mounts onto Verify, a fold (R1 guard).
    ctx.decisions.viewShown(id, frame: ctx.frame);
  }

  @override
  void didUpdateWidget(VerifyView old) {
    super.didUpdateWidget(old);
    if (old.requestId != widget.requestId) {
      old.ctx.inputs.focusFor(old.requestId).removeListener(_onFocus);
      ctx.inputs.focusFor(id).addListener(_onFocus);
      _autoReturn?.cancel();
      _autoReturn = null;
      ctx.decisions.viewShown(id, frame: ctx.frame);
    } else if (old.ctx.frame != ctx.frame) {
      ctx.decisions.noteFrame(ctx.frame);
    }
    if (old.ctx.decisions != ctx.decisions) {
      old.ctx.decisions.removeListener(_onDecisions);
      ctx.decisions.addListener(_onDecisions);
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

  AuthRequest? _listed() {
    final list = ref.watch(authRequestsProvider).valueOrNull ?? const [];
    for (final r in list) {
      if (r.id == id) return r;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final listed = _listed();
    final now = ref.watch(signalClockProvider)();
    // The countdown moves while the request can still be answered; the
    // tick also notices the moment its window closes.
    // The blocks fade up in turn when Verify opens (§13 A10); the band and
    // the dock stay put, and the entrance ends before the arming sweep.
    return EntranceScope(
      replayKey: id,
      child: SecondTick(
          active: listed != null && listed.isActionableAt(now),
          builder: _build),
    );
  }

  Widget _build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final d = ctx.decisions;
    d.noteFrame(ctx.frame);
    final now = ref.watch(signalClockProvider)();
    final listed = _listed();
    // Verify checks the window itself (F5, A2): a listed request whose five
    // minutes are over, or that has no creation date, is never actionable.
    final live = listed != null && listed.isActionableAt(now) ? listed : null;
    final snapshot = listed ?? ref.watch(lastSeenRequestsProvider)[id];
    final outcome = d.outcomeOf(id);
    if (snapshot == null) return ColoredBox(color: c.page);
    final answerable = ref.watch(answerableRequestsProvider);
    final history = ref.watch(historyProvider);
    final locale = ref.watch(localeProvider) ?? Localizations.localeOf(context);
    final setting = ref.watch(approveBiometricProvider);

    // The signal as it was when Verify opened (history changes once it is
    // answered; the band then shows the outcome anyway). Kept above the
    // layout switch, so a fold does not re-derive it.
    final signal = d.openedSignal(id, () => signalFor(snapshot, history));
    if (live != null &&
        signal.level == RiskLevel.deniedBefore &&
        d.warnOnce(id)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Haptics.warning());
    }

    final timedOut = outcome == null &&
        live == null &&
        snapshot.hasCreationDate &&
        snapshot.remaining(now) == Duration.zero;
    final gone = outcome == null && live == null && !timedOut;
    final ended = gone || timedOut; // no longer answerable, not by us
    final record = outcome != null || ended;
    final pace = live != null && outcome == null && answerable.length >= 2;
    final accountAlert = ref.watch(accountAlertProvider);
    final words = phraseWords(snapshot.fingerprint);
    final needsWord = live != null &&
        words.length >= 2 &&
        needsTypeWord(
            signal: signal,
            pendingCount: answerable.length,
            accountAlert: accountAlert);
    final n = needsWord
        ? ref.watch(wordIndexProvider).indexFor(id, wordCount: words.length)
        : null;
    if (live != null && outcome == null) d.rememberTypeWord(id, n);
    // Behind the deny follow-up the masked well and the field stay as they
    // were (B07).
    final keptWord =
        outcome == DecisionOutcome.denied ? d.typeWordOf(id) : null;
    final masked = n ?? keptWord;
    final matched = n != null && ctx.inputs.matched(id);
    final kind = ref.watch(biometricKindProvider);
    final frame = ctx.frame;
    final stacked = frame.isStacked;
    final focus = ctx.inputs.focusFor(id);
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final keyboard = insets > 0;
    // What the keyboard covers of this view: the pages end above the
    // bottom inset (the cover, the spread, Stand), the iPhone's view runs
    // to the window's edge (as PinArea measures it).
    final g = FrameGeometry.fromContext(context);
    final below = frame == UiFrame.phone ? 0.0 : g.padding.bottom;
    final kb = math.max(0.0, insets - below);
    // Compare-and-type (§5.9): compact frames, and Stand / Desk, where the
    // field moves up into the read zone.
    final typing = n != null &&
        focus.hasFocus &&
        keyboard &&
        (frame.isCompact || stacked);
    // Short of room above the keyboard (the cover and the iPhone in
    // landscape) the band, the field and the dock keep it; the pace strip
    // goes.
    final roomy = g.size.height - insets >= DsSize.typingPaceRoom;
    final ax = MediaQuery.textScalerOf(context).scale(17) > 17 * 1.6;
    final covered = !(ModalRoute.of(context)?.isCurrent ?? true);

    // ── Band ──
    final left = live?.remaining(now);
    final BandLevel level;
    final String word, reason;
    if (outcome == DecisionOutcome.approved) {
      (level, word, reason) =
          (BandLevel.approved, l.bandApproved, l.bandApprovedReason);
    } else if (outcome == DecisionOutcome.denied) {
      (level, word, reason) = (
        BandLevel.denied,
        l.bandDenied,
        l.bandDeniedReason(deviceTitle(
            l, snapshot.requestDeviceType, snapshot.requestDeviceTypeValue))
      );
    } else if (timedOut) {
      final at =
          snapshot.expiresAt.subtract(snapshot.serverClockOffset).toLocal();
      (level, word, reason) = (
        BandLevel.gone,
        l.bandExpired,
        l.bandExpiredReason(
            DateFormat('H:mm', locale.toLanguageTag()).format(at)),
      );
    } else if (gone) {
      (level, word, reason) = (BandLevel.gone, l.bandGone, l.bandGoneReason);
    } else {
      final copy = bandCopy(l, signal, now, locale);
      (level, word, reason) = (bandFor(signal.level), copy.word, copy.reason);
    }
    final timer = live != null && outcome == null ? left : null;
    final band = SignalBand(
      key: ValueKey('band_$id'),
      level: level,
      word: word,
      reason: reason,
      left: timer,
      compact: typing,
      stand: stacked,
      // "No longer pending" reads in two lines (B06, §5.1: 82).
      minHeight: gone && !typing && !stacked ? DsSize.bandTwoLine : null,
      padding: DsSize.cardInset,
      card: true,
      settle: live != null &&
          (signal.level == RiskLevel.newIp ||
              signal.level == RiskLevel.deniedBefore),
      semanticLabel: bandA11y(l, signal, word, reason, timer, outcome: record),
    );
    // §5.2 / §6: "1 of 3 at once — only one can be yours", the same for
    // every request (it says how many there are, not which one this is).
    final paceStrip = pace && (!typing || roomy)
        ? PaceStrip(l.verifyPace(1, answerable.length),
            stand: stacked, padding: DsSize.cardInset)
        : null;
    // §13 A11: the band and the pace strip are one rounded card inside the
    // page's margins (they no longer bleed to the edges).
    final signalCard = Padding(
      padding: EdgeInsets.fromLTRB(widget.contentPadding.left, widget.cardTop,
          widget.contentPadding.right, 0),
      child: ClipRRect(
        borderRadius: DsRadius.cardAll,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [band, if (paceStrip != null) paceStrip],
        ),
      ),
    );

    // ── Body blocks ──
    final session = ref.watch(sessionProvider).valueOrNull;
    final host =
        session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    // One LTR run in every locale: "alex@example.com · vault.example.com".
    final account = session == null ? '' : ltr('${session.email} · $host');
    final answered = outcome != null; // label2 record of an answer (B05)
    final device = deviceTitle(
        l, snapshot.requestDeviceType, snapshot.requestDeviceTypeValue);
    final question = Semantics(
      identifier: 'text_verify_question',
      header: true,
      child: Text(l.verifyQuestion,
          style: ds.text.title2.copyWith(color: answered ? c.label2 : c.label)),
    );
    final accountLine = Text(account,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ds.text.subhead.copyWith(color: c.label2));
    // Nothing asks to compare words that are not there (A1).
    final label = words.isEmpty
        ? null
        : Text(
            masked != null ? l.verifyCompareType(masked) : l.verifyCompareAll,
            style: ds.text.footnoteStrong.copyWith(color: c.label2),
          );
    final wells = words.isEmpty
        ? Semantics(
            identifier: 'text_fingerprint_unavailable',
            child: Text(l.dockNoPhrase,
                style: ds.text.subheadStrong.copyWith(color: c.danger)),
          )
        : PhraseWells(
            words: words,
            maskedIndex: masked == null || (record && keptWord == null)
                ? null
                : masked - 1,
            grid: stacked ? WellGrid.stand : WellGrid.compact,
            // Typed right: the masked well shows the word (§13 A10).
            revealMasked: matched,
            entranceFrom: 4,
            maxSize: frame.phraseSize,
            desk: frame == UiFrame.desk,
            typing: typing,
            dimmed: answered,
            maskedHint: l.verifyOtherScreen,
            wordLabel: (k, w) => l.verifyWordA11y(k, w),
            maskedSemantics: (k) => l.verifyWordHiddenA11y(k),
          );
    Widget? field;
    final fieldWord = n ?? keptWord;
    if (fieldWord != null &&
        fieldWord <= words.length &&
        (!record || keptWord != null)) {
      field = TypeWordField(
        key: ValueKey('type_word_$id'),
        expected: words[fieldWord - 1],
        controller: ctx.inputs.textFor(id),
        focusNode: focus,
        // Stand typing: in the read zone, on the page.
        onPage: !stacked || typing,
        placeholder: l.verifyFieldPlaceholder(fieldWord),
        mismatchText: l.verifyMismatch(fieldWord),
        onMatchChanged: (m) {
          ctx.inputs.setMatched(id, m);
          d.disarm(); // the sweep, then Approve unlocks
        },
      );
      // Its own element for screen readers (not merged into the pane).
      field = Semantics(container: true, child: field);
      if (record) {
        // A record: as it was, nothing to type any more.
        field = IgnorePointer(child: ExcludeFocus(child: field));
      }
      field = KeyedSubtree(key: _fieldKey, child: field);
    }
    final trust = signal.trust;
    final cells = EvidenceCells(
      deviceLabel: l.verifyDevice,
      device: device,
      deviceGlyph: deviceGlyph(
          snapshot.requestDeviceType, snapshot.requestDeviceTypeValue),
      networkLabel: l.verifyNetwork,
      ip: ipText(snapshot),
      stand: stacked,
      dimmed: answered,
      history: stacked
          ? (trust.denials > 0
              ? l.verifyDenialsN(trust.denials)
              : trust.approvals > 0
                  ? l.verifyApprovalsN(trust.approvals)
                  : l.verifyNoApprovals)
          : null,
    );

    // ── Dock ──
    final dock = _dock(
        l, live, outcome, ended, n, matched, kind, setting, words.isEmpty,
        typing: typing, hidden: covered && outcome == DecisionOutcome.denied);

    final pad = widget.contentPadding;
    final desk = frame == UiFrame.desk;
    final fieldGap = frame == UiFrame.phone ? 12.0 : 8.0;
    // Entrance slots (§13 A10, A11): question 0, account 1, who is asking
    // 2, label 3, the words 4–8 (inside [PhraseWells]), field 8.
    Widget slot(int i, Widget w) => EntranceItem(index: i, child: w);
    final labelIn = label == null ? null : slot(3, label);
    final fieldIn = field == null ? null : slot(8, field);
    final body = typing
        ? <Widget>[
            const SizedBox(height: 8),
            if (labelIn != null) ...[labelIn, const SizedBox(height: 8)],
            wells,
            if (fieldIn != null) ...[SizedBox(height: fieldGap), fieldIn],
          ]
        : <Widget>[
            // §13 A11: who is asking comes right under the question, then
            // the words to compare. Compact gaps 16 · 2 · 12 · 16 · 8; Stand
            // 10 · 2 · 8 · 10 · 8; Desk 8 · 2 · 6 · 8 · 6 (the read zone
            // ends above the fold band).
            SizedBox(height: desk ? 8 : (stacked ? 10 : 16)),
            slot(0, question),
            const SizedBox(height: 2),
            slot(1, accountLine),
            SizedBox(height: desk ? 6 : (stacked ? 8 : 12)),
            slot(2, cells),
            SizedBox(height: desk ? 8 : (stacked ? 10 : 16)),
            if (labelIn != null) ...[labelIn, SizedBox(height: desk ? 6 : 8)],
            wells,
            if (fieldIn != null && !stacked) ...[
              SizedBox(height: fieldGap),
              fieldIn
            ],
          ];
    // Vanished / expired: the snapshot at 60 % (B06), in its own colours.
    Widget snapshotOf(Widget child) =>
        ended ? Opacity(opacity: Ds.snapshotOpacity, child: child) : child;

    final paneId = ended ? 'verify_gone' : 'verify_pane';
    if (stacked && widget.standSplit != null) {
      return _stand(
          c, paneId, signalCard, null, body, fieldIn, dock, snapshotOf, ax,
          typing: typing,
          kb: kb,
          keyboardTop: g.size.height - insets,
          fold: g.fold!);
    }

    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final dockBox = Padding(
      padding: EdgeInsets.fromLTRB(
          pad.left, 8, pad.right, widget.dockBottom + bottomInset),
      child: dock,
    );
    final bodyColumn = Padding(
      padding: pad,
      child: snapshotOf(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
    );

    final Widget content;
    if (typing) {
      // The dock follows the field while there is room (§5.9: OUT, PH);
      // when the keyboard leaves too little (landscape) it stays pinned
      // above the keyboard and the body scrolls under the band, from its
      // end: the field stays in view. At accessibility sizes the band and
      // the pace strip scroll with the body, as without the keyboard: a
      // pinned band and the two-row dock would leave the field no room
      // (the iPhone in landscape).
      content =
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!ax) signalCard,
        Flexible(
            child: SingleChildScrollView(
                reverse: true,
                child: ax
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [signalCard, bodyColumn])
                    : bodyColumn)),
        Padding(
          padding: EdgeInsets.fromLTRB(
              pad.left, DsSize.s12, pad.right, DsSize.s8),
          child: dock,
        ),
      ]);
    } else if (ax) {
      // Accessibility sizes: the band and the pace strip scroll with the
      // body; the dock stays pinned and on screen.
      content =
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [signalCard, bodyColumn]),
          ),
        ),
        dockBox,
      ]);
    } else {
      content =
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        signalCard,
        Expanded(child: SingleChildScrollView(child: bodyColumn)),
        dockBox,
      ]);
    }
    return Semantics(
      identifier: paneId,
      container: true,
      child: ColoredBox(
        color: c.page,
        // The keyboard takes the bottom of the page: the dock stays above
        // it (§1.6: Deny is one tap while typing too), the body scrolls.
        child: Padding(
          padding: EdgeInsets.only(bottom: kb),
          child: MediaQuery.removeViewInsets(
              context: context, removeBottom: true, child: content),
        ),
      ),
    );
  }

  /// Stand / Desk: page on top (read zone), ground below (decide zone).
  ///
  /// Compare-and-type ([typing], §5.9): the field moves up into the read
  /// zone under the wells, 16 clear of the fold band; "Also waiting" and
  /// the hint hide; the dock rides 12 above the keyboard ([keyboardTop],
  /// window y), below the fold band. A keyboard that leaves it no room
  /// there puts the dock at the foot of the read zone instead (as Setup's
  /// primary on Stand): never in the band, never under the keyboard.
  Widget _stand(
      DsColors c,
      String paneId,
      Widget band,
      Widget? pace,
      List<Widget> body,
      Widget? field,
      Widget dock,
      Widget Function(Widget) snapshotOf,
      bool ax,
      {required bool typing,
      required double kb,
      required double keyboardTop,
      required Rect fold}) {
    final split = widget.standSplit!;
    final pad = widget.contentPadding;
    final dockH = ax ? 2 * DsSize.button + DsSize.s12 : DsSize.button;
    final dockBelow = !typing ||
        keyboardTop - DsSize.s12 - dockH >= fold.bottom + DsSize.s16;
    final dockBox = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 44.5),
      child: dock,
    );
    final bodyColumn = Padding(
      padding: pad,
      child: snapshotOf(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
    );
    Widget readZone = ax
        ? SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  band,
                  if (pace != null) pace,
                  bodyColumn,
                ]),
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            band,
            if (pace != null) pace,
            Expanded(child: SingleChildScrollView(child: bodyColumn)),
          ]);
    if (typing) {
      // 16 clear of the fold band (12 above a keyboard that reaches into
      // the read zone).
      readZone = Padding(
        padding: EdgeInsets.only(
            bottom: math.max(DsSize.s16, fold.top - keyboardTop + DsSize.s12)),
        child: dockBelow
            ? readZone
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: readZone),
                Padding(
                  padding:
                      EdgeInsets.fromLTRB(pad.left, DsSize.s12, pad.right, 0),
                  child: dockBox,
                ),
              ]),
      );
    }
    final decideZone = !dockBelow
        ? const SizedBox.shrink()
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (field != null && !typing)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 44.5),
                child: field,
              ),
            if (ctx.alsoWaiting != null && !typing) ...[
              const SizedBox(height: 24),
              Expanded(child: SingleChildScrollView(child: ctx.alsoWaiting!)),
            ] else
              const Spacer(),
            dockBox,
          ]);
    return Semantics(
      identifier: paneId,
      container: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: split.foldTop,
          child: ColoredBox(color: c.page, child: readZone),
        ),
        // §4.4: `page` down to the fold line, `ground` below it; nothing
        // but the two backgrounds in the fold band.
        SizedBox(
          height: (split.foldBottom - split.foldTop) / 2,
          child: ColoredBox(color: c.page),
        ),
        SizedBox(height: (split.foldBottom - split.foldTop) / 2),
        Expanded(
          child: Padding(
            // V-INP: the field 16 below the fold band (Stand 511, Desk 523).
            // Typing: the dock 12 above the keyboard.
            padding: EdgeInsets.fromLTRB(pad.left, 16, pad.right,
                typing && dockBelow ? kb + DsSize.s12 : widget.dockBottom),
            child: MediaQuery.removeViewInsets(
                context: context, removeBottom: true, child: decideZone),
          ),
        ),
      ]),
    );
  }

  Widget _dock(
    AppLocalizations l,
    AuthRequest? live,
    DecisionOutcome? outcome,
    bool ended,
    int? n,
    bool matched,
    BiometricKind kind,
    bool setting,
    bool noPhrase, {
    required bool typing,
    required bool hidden,
  }) {
    final d = ctx.decisions;
    // The looks follow the setting (also in the demo, which never asks);
    // the prompt itself follows [DecisionController.asksBiometric].
    final method = kind.label(l);
    final methodStart = kind.labelStart(l);
    final wide = !ctx.frame.isCompact &&
        ctx.frame != UiFrame.spread; // ≥ 480 wide: Stand / Desk
    final approveLabel =
        setting && wide ? l.dockApproveWith(method) : l.dockApprove;
    DockCopy copy(String hint) => DockCopy(
          // Compare-and-type mode: the hint hides (§5.9).
          hint: typing ? '' : hint,
          deny: l.dockDeny,
          approve: approveLabel,
          approveA11y: setting ? l.dockApproveWith(method) : l.dockApprove,
          touchIdPending: l.dockBiometricPending(methodStart),
          approving: l.dockApproving,
          tryAgain: l.reqTryAgain,
          offWhileShared: l.dockOffWhileShared,
          backToRequests: l.dockBackToRequests,
        );

    if (hidden) return const SizedBox.shrink();
    if (outcome != null || ended || live == null) {
      // Panes show nothing; compact gets "Back to requests" (§5.8).
      if (!ctx.frame.isCompact) return const SizedBox.shrink();
      return DecisionDock(
        state: DockState.outcome,
        copy: copy(outcome == DecisionOutcome.approved ? l.dockReturning : ''),
        onDeny: null,
        onApprove: null,
        onBack: ctx.onBack,
      );
    }

    final failure = d.failureOf(id);
    final denyError = d.denyErrorOf(id);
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
          hint = l.dockBiometricFailed(methodStart);
        case ApproveFailure.cancelled:
          // Not a failure: Approve is back to ready (§8.2).
          state = DockState.ready;
          hint = l.dockBiometricCancelled(methodStart);
          error = false;
        case ApproveFailure.lockedOut:
          state = DockState.lockedOut;
          hint = l.dockLockedOut(methodStart);
        case ApproveFailure.unavailable:
          state = DockState.lockedOut;
          hint = l.dockUnavailable(methodStart);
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
    if (denyError != null) {
      hint = denyErrorText(l, denyError);
      error = true;
    }

    return DecisionDock(
      state: state,
      copy: copy(hint),
      hintIsError: error,
      arming: d.arming,
      approveGlyph: setting ? kind.glyph : null,
      onDeny: () async {
        final ok = await d.deny(id);
        if (ok && mounted) ctx.onDenied(live);
      },
      onApprove: () => d.approve(
        id,
        ApprovePromptCopy(
          reason: l.approveBiometricReason,
          alerts: BiometricAlerts(
              lockedOut: l.biometricLockedOutAlertFor(methodStart), ok: l.ok),
        ),
      ),
    );
  }
}
