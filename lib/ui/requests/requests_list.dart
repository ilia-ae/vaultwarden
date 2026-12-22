// The Requests root (DESIGN.md §9 B02, B03, B25, B33, B41 left, B51): status
// header, banners, WAITING, ANSWERED · TODAY, or the all-clear face.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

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
import '../kit/rows.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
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
  final ScrollController? controller;

  @override
  ConsumerState<RequestsList> createState() => _RequestsListState();
}

class _RequestsListState extends ConsumerState<RequestsList> {
  final Set<String> _known = {};
  final Set<String> _fresh = {};
  bool _first = true;

  void _track(List<AuthRequest> requests) {
    final ids = requests.map((r) => r.id).toSet();
    if (_first) {
      _known.addAll(ids);
      _first = false;
      return;
    }
    for (final id in ids) {
      if (_known.add(id)) _fresh.add(id);
    }
    _known.retainAll(ids);
    _fresh.retainAll(ids);
  }

  @override
  Widget build(BuildContext context) =>
      // Countdowns and the "12 s ago" line move with time.
      SecondTick(builder: _build);

  Widget _build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final async = ref.watch(authRequestsProvider);
    final pending = async.valueOrNull ?? const <AuthRequest>[];
    _track(pending);
    final history = ref.watch(historyProvider);
    final now = ref.watch(signalClockProvider)();
    final watch = ref.watch(requestsWatchProvider);
    final session = ref.watch(sessionProvider).valueOrNull;
    final email = session?.email ?? '';
    final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final alert = ref.watch(accountAlertProvider);
    final locale = Localizations.localeOf(context).toLanguageTag();

    final children = <Widget>[];

    // ── Header ──
    final watchLine = watch.offline
        ? l.reqOffline(agoText(l, watch.lastChecked, now))
        : watch.checking && watch.lastChecked == null
            ? l.reqChecking
            : l.reqListening(ltr(host), agoText(l, watch.lastChecked, now));
    final watchState = watch.offline
        ? WatchState.offline
        : (watch.checking && watch.lastChecked == null
            ? WatchState.checking
            : WatchState.listening);
    void refresh() => ref.read(authRequestsProvider.notifier).refresh();
    switch (widget.header) {
      case RequestsHeaderStyle.status:
        children.add(StatusHeader(
          email: email,
          watchLine: watchLine,
          state: watchState,
          actionLabel: watch.offline ? l.reqTryAgain : l.reqCheckNow,
          onAction: refresh,
          actionIdentifier: 'btn_refresh',
          demoLabel: demoActive ? l.reqDemoPill.toUpperCase() : null,
        ));
      case RequestsHeaderStyle.titled:
        children.add(Semantics(
          header: true,
          child: Text(l.tabRequests, style: ds.text.title3),
        ));
        children.add(const SizedBox(height: 4));
        children.add(Text('${ltr(email)} · ${ltr(host)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ds.text.subhead.copyWith(color: c.label2)));
        children.add(const SizedBox(height: 4));
        // Watch line with "Check now" trailing on the same line (§9.6).
        children.add(Row(children: [
          if (watchState == WatchState.checking)
            const DsSpinner(size: 14)
          else
            Glyph(
                watchState == WatchState.offline
                    ? AppGlyph.wifiSlash
                    : AppGlyph.radiowaves,
                size: 14,
                color: watchState == WatchState.offline ? c.caution : c.label2),
          const SizedBox(width: 6),
          Expanded(
            child: Text(watchLine,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ds.text.footnote.copyWith(
                    color: watchState == WatchState.offline ? c.caution : c.label2)),
          ),
          DsButton.text(
            label: watch.offline ? l.reqTryAgain : l.reqCheckNow,
            onPressed: refresh,
            semanticsIdentifier: 'btn_refresh',
          ),
        ]));
      case RequestsHeaderStyle.none:
        break;
    }

    // ── Errors ──
    if (async.hasError && pending.isEmpty) {
      children.add(const SizedBox(height: 16));
      children.add(DsBanner(
        kind: BannerKind.danger,
        text: l.reqLoadFailed,
        detail: async.error.toString().contains('401') ? l.reqStopped : null,
        trailing: DsButton.inline(label: l.reqTryAgain, onPressed: refresh, onBanner: true),
      ));
    }

    // ── Banners ──
    if (alert) {
      children.add(const SizedBox(height: 16));
      children.add(DsBanner(
        kind: BannerKind.account,
        text: l.reqAccountBanner,
        detail: l.reqAccountDetail(recentDenials(history, now)),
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
    if (widget.showWaiting && pending.length >= 2) {
      children.add(const SizedBox(height: 16));
      children.add(DsBanner(
        kind: BannerKind.pace,
        text: l.reqPaceBanner(pending.length),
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
      children.add(const SizedBox(height: 16));
      children.add(SectionHeader(l.reqWaiting(pending.length)));
      children.add(InsetBox(dividerIndent: 60, children: [
        for (var i = 0; i < pending.length; i++)
          _row(l, pending[i], i, history, now),
      ]));
    }

    // ── Empty ──
    if (pending.isEmpty && widget.emptyFace && !async.isLoading) {
      final week = ref.watch(weeklyStatsProvider);
      children.add(const SizedBox(height: 40));
      children.add(Semantics(
        identifier: 'verify_empty',
        container: true,
        child: StatusFace(
          tile: const SignalTile(SignalKind.neutral, size: 48),
          title: l.reqEmptyTitle,
          subtitle: l.reqEmptyBody,
          footnote: week.isEmpty
              ? null
              : l.reqWeekly(week.approved, week.denied, week.expired),
        ),
      ));
    }

    // ── Answered today ──
    if (widget.showAnswered && history.isNotEmpty) {
      final today = history
          .where((e) {
            final t = e.respondedAt.toLocal();
            return t.year == now.year && t.month == now.month && t.day == now.day;
          })
          .take(2)
          .toList();
      children.add(SizedBox(height: pending.isEmpty ? 32 : 16));
      if (today.isNotEmpty) children.add(SectionHeader(l.reqAnsweredToday));
      children.add(InsetBox(dividerIndent: 46, children: [
        for (final e in today)
          historyRow(context, l, e, locale, now,
              onTap: () => widget.onOpenHistoryEntry(e.requestId)),
        NavRow(
          label: l.reqAllHistory,
          link: true,
          onTap: widget.onAllHistory,
          identifier: 'btn_all_history',
        ),
      ]));
    }

    return ListView(
      controller: widget.controller,
      padding: widget.padding,
      children: children,
    );
  }

  Widget _row(AppLocalizations l, AuthRequest r, int i,
      List<HistoryEntry> history, DateTime now) =>
      requestRow(l, r, i, history, now,
          selected: widget.selectedId == r.id,
          highlight: _fresh.remove(r.id),
          onTap: () => widget.onOpen(r.id));
}

/// One waiting request (§5.10); [alsoWaiting] = the Stand variant.
Widget requestRow(AppLocalizations l, AuthRequest r, int i,
    List<HistoryEntry> history, DateTime now,
    {bool selected = false,
    bool highlight = false,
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
        '${l.bandTimeLeftA11y(left.inMinutes, left.inSeconds % 60)}',
    identifier: 'request_row_$i',
    selected: selected,
    highlight: highlight,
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
    final pending = (ref.watch(authRequestsProvider).valueOrNull ?? const <AuthRequest>[])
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
  final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
  final time = sameDay || !showDate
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
  final answer = secs == null || secs < 0 || secs > 3600 ? null : '$secs s';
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
