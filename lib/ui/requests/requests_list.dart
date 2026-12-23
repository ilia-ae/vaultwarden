// The Requests root (DESIGN.md §9 B02, B03, B25, B33, B41 left, B51): status
// header, banners, WAITING, ANSWERED · TODAY, or the all-clear face.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app.dart' show storeScreenshotBuild;
import '../../demo_fixtures.dart' show demoActive;
import '../../l10n/app_localizations.dart';
import '../../models/auth_request.dart';
import '../../models/risk.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/verify_state.dart';
import '../../theme/ds.dart';
import '../kit/controls.dart';
import '../kit/faces.dart';
import '../kit/motion.dart';
import '../kit/rows.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
import '../frame.dart';
import '../kit/tick.dart';
import 'request_view.dart';

/// How the header of the list looks.
enum RequestsHeaderStyle {
  /// Phone / cover root: email + Check now, watch line (§5.13).
  status,

  /// Spread left page: title3 "Requests", account line, watch line.
  titled,

  /// No header (Stand bottom half: the top bar carries the title).
  none,
}

/// "12 s ago" / "2 min ago".
String agoText(AppLocalizations l, DateTime? then, DateTime now) {
  if (then == null) return l.reqAgoNow;
  final d = now.difference(then);
  if (d.inSeconds < 5) return l.reqAgoNow;
  if (d.inMinutes < 1) return l.reqAgoSeconds(d.inSeconds);
  return l.reqAgoMinutes(d.inMinutes);
}

class RequestsList extends ConsumerStatefulWidget {
  const RequestsList({
    super.key,
    required this.onOpen,
    required this.onAllHistory,
    required this.onDenyAll,
    required this.onSecure,
    required this.onOpenHistoryEntry,
    this.header = RequestsHeaderStyle.status,
    this.selectedId,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
    this.showWaiting = true,
    this.showAnswered = true,
    this.emptyFace = true,
    this.emptyBody = true,
    this.emptyPulse = true,
    this.onBodyTop,
    this.controller,
  });

  final void Function(String requestId) onOpen;
  final VoidCallback onAllHistory;
  final VoidCallback onDenyAll;
  final VoidCallback onSecure;
  final void Function(String requestId) onOpenHistoryEntry;
  final RequestsHeaderStyle header;

  /// The selected row on the inner display.
  final String? selectedId;
  final EdgeInsets padding;
  final bool showWaiting;
  final bool showAnswered;

  /// Show the all-clear status face when nothing waits (compact, spread
  /// left page); Stand shows it in the top half instead.
  final bool emptyFace;

  /// The face's "Start “Log in with device” …" line; the spread leaves it
  /// to its right page, which says how (§13 A10).
  final bool emptyBody;

  /// The listening pulse on the face (not on the spread's left page: its
  /// right page carries it).
  final bool emptyPulse;

  /// Where the first block under the header starts, from the top of the
  /// list (unscrolled): the spread's right page puts its face on the same
  /// line (§13 A10).
  final ValueChanged<double>? onBodyTop;
  final ScrollController? controller;

  @override
  ConsumerState<RequestsList> createState() => _RequestsListState();
}

class _RequestsListState extends ConsumerState<RequestsList> {
  final Set<String> _known = {};
  final Set<String> _fresh = {};
  bool _first = true;

  /// Arrivals while the list is scrolled (§8.3): held above the visible
  /// rows, so nothing under the finger moves, until the user goes to the
  /// top (the "N new" capsule, or a scroll back up).
  final Set<String> _held = {};
  ScrollController? _own;
  ScrollController get _scroll =>
      widget.controller ?? (_own ??= ScrollController());

  /// The first block under the header ([RequestsList.onBodyTop]).
  final _bodyKey = GlobalKey(debugLabel: 'requests_body_top');
  double? _bodyTop;

  void _reportBodyTop() {
    final report = widget.onBodyTop;
    if (report == null || !mounted) return;
    final box = _bodyKey.currentContext?.findRenderObject();
    final list = context.findRenderObject();
    if (box is! RenderBox || list is! RenderBox) return;
    if (!box.attached || !list.attached || !box.hasSize) return;
    final scrolled = _scroll.hasClients && _scroll.positions.length == 1
        ? _scroll.offset
        : 0.0;
    final y = box.localToGlobal(Offset.zero, ancestor: list).dy + scrolled;
    if (_bodyTop == null || (y - _bodyTop!).abs() > 0.5) {
      _bodyTop = y;
      report(y);
    }
  }

  bool get _scrolled =>
      _scroll.hasClients && _scroll.positions.length == 1 && _scroll.offset > 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(RequestsList old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      (old.controller ?? _own)?.removeListener(_onScroll);
      _scroll.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _own?.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Back at the top by hand: the held arrivals come in.
    if (_held.isNotEmpty && !_scrolled) _release();
  }

  void _release() {
    if (!mounted) return;
    setState(() {
      _fresh.addAll(_held);
      _held.clear();
    });
  }

  /// Notes arrivals. Requests already waiting when the list first loads
  /// are not arrivals (no flash, no grow-in).
  void _track(List<AuthRequest> requests) {
    final ids = requests.map((r) => r.id).toSet();
    if (_first) {
      _known.addAll(ids);
      _first = false;
      return;
    }
    final scrolled = _scrolled;
    for (final id in ids) {
      if (_known.add(id)) (scrolled ? _held : _fresh).add(id);
    }
    _known.retainAll(ids);
    _fresh.retainAll(ids);
    _held.retainAll(ids);
  }

  void _toTop() {
    _release();
    if (!_scroll.hasClients) return;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: DsMotion.push, curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) =>
      // Countdowns and the "12 s ago" line move with time. The blocks fade
      // up one after another when the list appears (§13 A10).
      EntranceScope(child: SecondTick(builder: _build));

  Widget _build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final async = ref.watch(authRequestsProvider);
    final now = ref.watch(signalClockProvider)();
    // What can still be answered: a request whose window closed leaves the
    // rows and the counts by the clock, before the list drops it (F5). One
    // without a creation date stays listed (its Verify says it cannot be
    // approved, A2) but counts for nothing.
    final answerable = ref.watch(answerableRequestsProvider);
    final listed = [
      for (final r in async.valueOrNull ?? const <AuthRequest>[])
        if (!r.hasCreationDate || r.isActionableAt(now)) r,
    ];
    // Only a settled list counts: while the provider (re)loads it still
    // holds the previous value (the empty list of a locked or signed-out
    // container), and taking that as the first load would make the rows
    // of the real first load look like arrivals (§3.8: no flash, no
    // grow-in for what was already waiting).
    if (async.hasValue && !async.isLoading) _track(listed);
    final pending = [
      for (final r in listed)
        if (!_held.contains(r.id)) r,
    ];
    final history = ref.watch(historyProvider);
    final watch = ref.watch(requestsWatchProvider);
    final session = ref.watch(sessionProvider).valueOrNull;
    final email = session?.email ?? '';
    final host =
        session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final alert = ref.watch(accountAlertProvider);
    final locale = Localizations.localeOf(context).toLanguageTag();

    final children = <Widget>[];
    void gap(double h) => children.add(SizedBox(height: h));
    // The all-clear face shows (nothing waits, the list has loaded).
    final emptyShown =
        pending.isEmpty && widget.emptyFace && !async.isLoading;
    final firstLoad = async.isLoading && !async.hasValue;

    // ── Header ──
    // Never claim a check that did not happen (offline before the first
    // successful one).
    final watchLine = watch.offline
        ? (watch.lastChecked == null
            ? l.reqOfflineNoCheck
            : l.reqOffline(agoText(l, watch.lastChecked, now)))
        : watch.checking && watch.lastChecked == null
            ? l.reqChecking
            : widget.header == RequestsHeaderStyle.titled
                // The spread says the host on the account line above (B41).
                ? l.reqListeningChecked(agoText(l, watch.lastChecked, now))
                : l.reqListening(ltr(host), agoText(l, watch.lastChecked, now));
    final watchState = watch.offline
        ? WatchState.offline
        : (watch.checking && watch.lastChecked == null
            ? WatchState.checking
            : WatchState.listening);
    void refresh() => ref.read(authRequestsProvider.notifier).refresh();
    Widget checkNow() => CheckNowButton(
          label: watch.offline ? l.reqTryAgain : l.reqCheckNow,
          onPressed: refresh,
          checking: watch.checking,
          identifier: 'btn_refresh',
        );
    switch (widget.header) {
      case RequestsHeaderStyle.status:
        children.add(StatusHeader(
          email: email,
          watchLine: watchLine,
          state: watchState,
          actionLabel: watch.offline ? l.reqTryAgain : l.reqCheckNow,
          onAction: refresh,
          actionIdentifier: 'btn_refresh',
          // Store screenshots show the app as it is used, no DEMO pill.
          demoLabel: demoActive && !storeScreenshotBuild
              ? l.reqDemoPill.toUpperCase()
              : null,
        ));
      case RequestsHeaderStyle.titled:
        // B41 / §13 A11: title3; under it the account and the watch line
        // with the "Check now" capsule trailing. With nothing waiting the
        // face below carries them (under "No sign-in requests"): the
        // header is the title alone.
        final title = Semantics(
          header: true,
          child: Text(l.tabRequests, style: ds.text.title3),
        );
        if (emptyShown) {
          children.add(title);
        } else {
          children.add(Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              const SizedBox(height: 4),
              Row(children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(ltr('$email · $host'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ds.text.subhead.copyWith(color: c.label2)),
                      const SizedBox(height: 4),
                      WatchLine(
                          text: watchLine, state: watchState, maxLines: 1),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                checkNow(),
              ]),
            ],
          ));
        }
      case RequestsHeaderStyle.none:
        break;
    }
    final afterHeader = children.length;

    // ── Demo: a fresh incoming request on demand (RD-29a; never in store
    // screenshots) ──
    if (demoActive && !storeScreenshotBuild) {
      gap(12);
      children.add(Align(
        alignment: AlignmentDirectional.centerStart,
        child: DsButton.inline(
          label: '+ ${l.demoAddRequest}',
          semanticsIdentifier: 'btn_add_demo',
          onPressed: () =>
              ref.read(authRequestsProvider.notifier).addDemoRequest(),
        ),
      ));
    }

    // ── A Deny all that sent nothing: said in words ──
    final denyAllError = ref.watch(denyAllFailureProvider);
    if (denyAllError != null) {
      gap(16);
      children.add(Semantics(
        liveRegion: true,
        child: DsBanner(
            kind: BannerKind.danger, text: denyErrorText(l, denyAllError)),
      ));
    }

    // ── Errors ──
    if (async.hasError && pending.isEmpty) {
      gap(16);
      children.add(DsBanner(
        kind: BannerKind.danger,
        text: l.reqLoadFailed,
        detail: async.error.toString().contains('401') ? l.reqStopped : null,
        trailing: DsButton.inline(
            label: l.reqTryAgain, onPressed: refresh, onBanner: true),
      ));
    }

    // ── Banners ──
    if (alert) {
      gap(16);
      children.add(DsBanner(
        kind: BannerKind.account,
        text: l.reqAccountBanner,
        detail: l.reqAccountDetailN(recentDenials(history, now)),
        trailing: Semantics(
          button: true,
          child: GestureDetector(
            onTap: widget.onSecure,
            behavior: HitTestBehavior.opaque,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Center(
                child: Text('${l.reqSecure} ›',
                    style: ds.text.subheadStrong.copyWith(color: c.label)),
              ),
            ),
          ),
        ),
      ));
    }
    final atOnce = answerable.where((r) => !_held.contains(r.id)).length;
    if (widget.showWaiting && atOnce >= 2) {
      gap(16);
      children.add(DsBanner(
        kind: BannerKind.pace,
        text: l.reqPaceBannerN(atOnce),
        trailing: DsButton.inline(
          label: l.reqDenyAll,
          destructive: true,
          onBanner: true,
          onPressed: widget.onDenyAll,
          semanticsIdentifier: 'btn_deny_all',
        ),
      ));
    }

    // ── Waiting ──
    if (widget.showWaiting && pending.isNotEmpty) {
      gap(16);
      children.add(SectionHeader(l.reqWaiting(pending.length)));
      children.add(InsetBox(dividerIndent: 60, children: [
        for (var i = 0; i < pending.length; i++)
          _row(l, pending[i], i, history, now),
      ]));
    }

    // ── First load: placeholder rows shimmer until the list arrives ──
    if (firstLoad && widget.showWaiting && widget.emptyFace) {
      gap(16);
      children.add(const _LoadingRows());
    }

    // ── Empty ──
    if (emptyShown) {
      final week = ref.watch(weeklyStatsProvider);
      final titled = widget.header == RequestsHeaderStyle.titled;
      // Status header to the face: 40 on the iPhone (B03, 106 → 146), 32 on
      // the cover (B33, 56 → 88); under the spread's title 32.
      gap(titled ||
              FrameGeometry.fromContext(context).frame == UiFrame.cover
          ? 32
          : 40);
      children.add(Semantics(
        identifier: 'verify_empty',
        container: true,
        child: StatusFace(
          tile: const SignalTile(SignalKind.neutral, size: 48),
          title: l.reqEmptyTitle,
          // The spread (§13 A11): the account, the watch line and "Check
          // now" under the title; its right page says how to sign in.
          subtitle: titled
              ? ltr('$email · $host')
              : (widget.emptyBody ? l.reqEmptyBody : null),
          status: titled ? WatchLine(text: watchLine, state: watchState) : null,
          action: titled ? checkNow() : null,
          footnote: week.isEmpty
              ? null
              : l.reqWeekly(week.approved, week.denied, week.expired),
          pulse: widget.emptyPulse && watchState == WatchState.listening,
        ),
      ));
    }

    // ── Answered today (Stand: today, yesterday, then All history in its
    // own box, B51) ──
    if (widget.showAnswered && history.isNotEmpty) {
      bool onDay(HistoryEntry e, int daysAgo) {
        final t = e.respondedAt.toLocal();
        final d = DateTime(now.year, now.month, now.day - daysAgo);
        return t.year == d.year && t.month == d.month && t.day == d.day;
      }

      final stand = widget.header == RequestsHeaderStyle.none;
      final today = history.where((e) => onDay(e, 0)).take(2).toList();
      final yesterday = stand
          ? history.where((e) => onDay(e, 1)).take(2).toList()
          : const <HistoryEntry>[];
      Widget row(HistoryEntry e) => historyRow(context, l, e, locale, now,
          onTap: () => widget.onOpenHistoryEntry(e.requestId));
      // The link starts under the row text (B02: x 62 = box + 46).
      final allHistory = NavRow(
        label: l.reqAllHistory,
        link: true,
        onTap: widget.onAllHistory,
        identifier: 'btn_all_history',
        padding: EdgeInsetsDirectional.only(
            start: stand ? 16 : HistoryRow.dividerIndent, end: 12),
      );
      gap(pending.isEmpty && widget.emptyFace ? 32 : 16);
      if (today.isNotEmpty) children.add(SectionHeader(l.reqAnsweredToday));
      if (stand) {
        if (today.isNotEmpty) {
          children.add(InsetBox(
              dividerIndent: 46, children: [for (final e in today) row(e)]));
        }
        if (yesterday.isNotEmpty) {
          if (today.isNotEmpty) children.add(const SizedBox(height: 24));
          children.add(SectionHeader(l.histYesterday));
          children.add(InsetBox(
              dividerIndent: 46,
              children: [for (final e in yesterday) row(e)]));
        }
        if (today.isNotEmpty || yesterday.isNotEmpty) {
          children.add(const SizedBox(height: 24));
        }
        children.add(InsetBox(children: [allHistory]));
      } else {
        children.add(InsetBox(dividerIndent: 46, children: [
          for (final e in today) row(e),
          allHistory,
        ]));
      }
    }

    // Every block in its slot of the entrance; the first block under the
    // header is measured outside its fade-up, so the rise never shows in
    // [RequestsList.onBodyTop].
    var probed = widget.onBodyTop == null;
    var slot = 0;
    final blocks = <Widget>[
      for (final (i, w) in children.indexed)
        if (w is SizedBox && w.child == null)
          w
        else
          () {
            Widget b = EntranceItem(index: slot++, child: w);
            if (!probed && i >= afterHeader) {
              probed = true;
              b = KeyedSubtree(key: _bodyKey, child: b);
            }
            return b;
          }(),
    ];
    if (widget.onBodyTop != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reportBodyTop());
    }
    final list = ListView(
      controller: _scroll,
      padding: widget.padding,
      children: blocks,
    );
    if (_held.isEmpty) return list;
    return Stack(children: [
      list,
      Positioned(
        top: 8,
        left: 0,
        right: 0,
        child: Center(
          child: _NewArrivals(
            label: l.reqNewArrivals(_held.length),
            onTap: _toTop,
          ),
        ),
      ),
    ]);
  }

  Widget _row(AppLocalizations l, AuthRequest r, int i,
      List<HistoryEntry> history, DateTime now) {
    final fresh = _fresh.remove(r.id);
    return requestRow(l, r, i, history, now,
        selected: widget.selectedId == r.id,
        highlight: fresh,
        growIn: fresh,
        onTap: () => widget.onOpen(r.id));
  }
}

/// Two placeholder request rows while the first list loads (§13 A11): the
/// row's tile and lines as `control` bars, a highlight sweeping over them
/// while motion is on. Nothing in them to read.
class _LoadingRows extends StatelessWidget {
  const _LoadingRows();

  @override
  Widget build(BuildContext context) {
    final c = Ds.of(context).colors;
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
              color: c.control, borderRadius: DsRadius.skeletonAll),
        );
    Widget row() => SizedBox(
          height: DsSize.rowRequest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                    color: c.control, borderRadius: DsRadius.tile(36)),
              ),
              const SizedBox(width: 12),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [bar(150, 14), const SizedBox(height: 8), bar(96, 10)],
              ),
            ]),
          ),
        );
    Widget rows = InsetBox(dividerIndent: 60, children: [row(), row()]);
    if (Motion.on(context)) {
      rows = rows
          .animate(onPlay: (a) => a.repeat())
          .shimmer(duration: DsMotion.shimmer, color: c.controlPressed);
    }
    return ExcludeSemantics(child: rows);
  }
}

/// The glass "1 new ↑" capsule at the top of a scrolled list (§8.3): 36
/// tall; a tap goes to the top.
class _NewArrivals extends StatelessWidget {
  const _NewArrivals({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ds = Ds.of(context);
    const h = 36.0;
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      excludeChildSemantics: true,
      child: Glass(
        borderRadius: DsRadius.capsule(h),
        child: SizedBox(
          height: h,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label,
                  style:
                      ds.text.subheadStrong.copyWith(color: ds.colors.label)),
              const SizedBox(width: 6),
              Text('↑',
                  style:
                      ds.text.subheadStrong.copyWith(color: ds.colors.label)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One waiting request (§5.10); [alsoWaiting] = the Stand variant.
Widget requestRow(AppLocalizations l, AuthRequest r, int i,
    List<HistoryEntry> history, DateTime now,
    {bool selected = false,
    bool highlight = false,
    bool growIn = false,
    bool alsoWaiting = false,
    VoidCallback? onTap}) {
  final s = signalFor(r, history);
  final chip = chipFor(l, s.level);
  final title = deviceTitle(l, r.requestDeviceType, r.requestDeviceTypeValue);
  final left = r.remaining(now);
  return RequestRow(
    key: ValueKey('row_${r.id}'),
    kind: tileFor(s.level),
    title: title,
    ip: ipText(r),
    left: left,
    chip: DsChip(chip.kind, chip.text),
    semanticLabel: '$title, ${ipText(r)}, ${chip.text}, '
        '${timeLeftA11y(l, left)}',
    identifier: 'request_row_$i',
    selected: selected,
    highlight: highlight,
    growIn: growIn,
    alsoWaiting: alsoWaiting,
    onTap: onTap,
  );
}

/// "Also waiting · 2" under Verify on Stand / Desk (§9 B49).
class AlsoWaiting extends ConsumerWidget {
  const AlsoWaiting({super.key, required this.exceptId, required this.onOpen});

  final String exceptId;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final pending = ref
        .watch(answerableRequestsProvider)
        .where((r) => r.id != exceptId)
        .toList();
    if (pending.isEmpty) return const SizedBox.shrink();
    final history = ref.watch(historyProvider);
    final clock = ref.watch(signalClockProvider);
    return SecondTick(builder: (context) {
      final now = clock();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader(l.reqAlsoWaiting(pending.length)),
        InsetBox(dividerIndent: 52, children: [
          for (var i = 0; i < pending.length; i++)
            requestRow(l, pending[i], i + 1, history, now,
                alsoWaiting: true, onTap: () => onOpen(pending[i].id)),
        ]),
      ]);
    });
  }
}

/// One history row (§5.11).
Widget historyRow(BuildContext context, AppLocalizations l, HistoryEntry e,
    String locale, DateTime now,
    {VoidCallback? onTap, bool selected = false, bool showDate = false}) {
  final t = e.respondedAt.toLocal();
  // Today and yesterday show the time (their group says the day, B09);
  // older days the date.
  final day = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  final recent = !day.isBefore(today.subtract(const Duration(days: 1)));
  final time = recent || !showDate
      ? DateFormat.Hm(locale).format(t)
      : DateFormat.MMMd(locale).format(t);
  final outcome = e.expired
      ? HistoryOutcome.expired
      : (e.approved ? HistoryOutcome.approved : HistoryOutcome.denied);
  final word = switch (outcome) {
    HistoryOutcome.approved => l.histApproved,
    HistoryOutcome.denied => l.histDenied,
    HistoryOutcome.expired => l.histExpired,
  };
  final title = deviceTitle(l, e.deviceType, e.deviceTypeValue);
  final secs = e.expired ? null : e.responseTime.inSeconds;
  final answer = secs == null || secs < 0 || secs > 3600
      ? null
      : l.histAnswerSeconds(secs);
  return HistoryRow(
    key: ValueKey('hist_${e.requestId}'),
    outcome: outcome,
    title: title,
    time: time,
    outcomeWord: word,
    ip: e.ipAddress.trim().isEmpty ? '—' : e.ipAddress.trim(),
    answerTime: answer,
    semanticLabel: '$title, $word, $time',
    selected: selected,
    onTap: onTap,
  );
}
