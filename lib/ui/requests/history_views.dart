// History (DESIGN.md §9 B09, B35, B43, B52): the list with its filter, and
// the detail of one answered request ("at the time" vs "now").
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../models/risk.dart';
import '../../providers/auth_requests_provider.dart';
import '../../providers/session_provider.dart';
import '../../providers/verify_state.dart';
import '../../theme/ds.dart';
import '../frame.dart';
import '../kit/controls.dart';
import '../kit/decision.dart';
import '../kit/faces.dart';
import '../kit/phrase.dart';
import '../kit/rows.dart';
import '../kit/signal.dart';
import '../kit/surface.dart';
import 'request_view.dart';
import 'requests_list.dart' show historyRow;

/// The filter of the History list.
enum HistoryFilter { all, approved, denied, expired }

final historyFilterProvider = StateProvider<HistoryFilter>((_) => HistoryFilter.all);

bool _matches(HistoryEntry e, HistoryFilter f) => switch (f) {
      HistoryFilter.all => true,
      HistoryFilter.approved => !e.expired && e.approved,
      HistoryFilter.denied => !e.expired && !e.approved,
      HistoryFilter.expired => e.expired,
    };

/// The History list: segmented filter, day groups, footer.
class HistoryList extends ConsumerWidget {
  const HistoryList({
    super.key,
    required this.onOpen,
    this.selectedId,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 24),
    this.header,
  });

  final void Function(String requestId) onOpen;
  final String? selectedId;
  final EdgeInsets padding;

  /// Spread / cover: the page's own title row above the filter.
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final filter = ref.watch(historyFilterProvider);
    final history = ref.watch(historyProvider).where((e) => _matches(e, filter)).toList();
    final locale = Localizations.localeOf(context).toLanguageTag();
    final now = ref.watch(signalClockProvider)();

    String groupOf(DateTime t) {
      final d = DateTime(t.year, t.month, t.day);
      final today = DateTime(now.year, now.month, now.day);
      if (d == today) return l.histToday;
      if (d == today.subtract(const Duration(days: 1))) return l.histYesterday;
      return DateFormat.MMMd(locale).format(t);
    }

    final groups = <String, List<HistoryEntry>>{};
    for (final e in history) {
      groups.putIfAbsent(groupOf(e.respondedAt.toLocal()), () => []).add(e);
    }

    return ListView(
      padding: padding,
      children: [
        if (header != null) ...[header!, const SizedBox(height: 12)],
        DsSegmented<HistoryFilter>(
          selected: filter,
          segments: [
            DsSegment(HistoryFilter.all, l.histFilterAll),
            DsSegment(HistoryFilter.approved, l.histApproved),
            DsSegment(HistoryFilter.denied, l.histDenied),
            DsSegment(HistoryFilter.expired, l.histExpired),
          ],
          onChanged: (f) => ref.read(historyFilterProvider.notifier).state = f,
        ),
        if (groups.isEmpty) ...[
          const SizedBox(height: 40),
          StatusFace(
            tile: const SignalTile(SignalKind.time, size: 48),
            title: l.histEmpty,
          ),
        ],
        for (final g in groups.entries) ...[
          const SizedBox(height: 24),
          SectionHeader(g.key),
          InsetBox(dividerIndent: 46, children: [
            for (final e in g.value)
              historyRow(context, l, e, locale, now,
                  showDate: true,
                  selected: e.requestId == selectedId,
                  onTap: () => onOpen(e.requestId)),
          ]),
        ],
        if (groups.isNotEmpty) SectionFooter(l.histFooter),
        Text('', style: ds.text.footnote),
      ],
    );
  }
}

/// History detail of one entry (B43 right page, B52 top half).
class HistoryDetail extends ConsumerWidget {
  const HistoryDetail({
    super.key,
    required this.requestId,
    required this.frame,
    required this.onWasntMe,
    required this.onOpenWaiting,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final String requestId;
  final UiFrame frame;
  final VoidCallback onWasntMe;
  final void Function(String requestId) onOpenWaiting;
  final EdgeInsets contentPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final ds = Ds.of(context);
    final c = ds.colors;
    final history = ref.watch(historyProvider);
    HistoryEntry? e;
    for (final h in history) {
      if (h.requestId == requestId) e = h;
    }
    if (e == null) return ColoredBox(color: c.page);
    final entry = e;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final t = entry.respondedAt.toLocal();
    final now = ref.watch(signalClockProvider)();
    final today = t.year == now.year && t.month == now.month && t.day == now.day;
    final when = today
        ? l.histTodayAt(DateFormat.Hm(locale).format(t))
        : DateFormat.MMMd(locale).add_Hm().format(t);
    final secs = entry.expired ? null : entry.responseTime.inSeconds;
    final reason = secs == null || secs < 0 || secs > 3600
        ? when
        : '$when · ${l.histAnsweredIn(secs)}';
    final (level, word) = entry.expired
        ? (BandLevel.gone, l.bandExpired)
        : entry.approved
            ? (BandLevel.approved, l.bandApproved)
            : (BandLevel.denied, l.bandDenied);
    final stacked = frame.isStacked;

    // Signal at the time, and from this IP now.
    final atTime = switch (entry.signal) {
      'seenBefore' => (SignalKind.neutral, l.histSignalSeen),
      'deniedBefore' => (SignalKind.danger, l.histSignalDenied),
      'unknownIp' => (SignalKind.caution, l.histSignalUnknown),
      'newIp' => (SignalKind.caution, l.histSignalNew),
      _ => null,
    };
    final nowSignal = signalForIp(entry.ipAddress, history);
    final pending = ref.watch(authRequestsProvider).valueOrNull ?? const [];
    final waiting = pending
        .where((r) =>
            r.requestIpAddress.trim().isNotEmpty &&
            r.requestIpAddress.trim().toLowerCase() ==
                entry.ipAddress.trim().toLowerCase())
        .toList();
    final words = phraseWords(entry.fingerprint);
    final session = ref.watch(sessionProvider).valueOrNull;
    final host = session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final device = deviceTitle(l, entry.deviceType, entry.deviceTypeValue);

    final nowWord = switch (nowSignal.level) {
      RiskLevel.seenBefore => l.histSignalSeen,
      RiskLevel.deniedBefore => l.histSignalDenied,
      RiskLevel.newIp => l.bandNewIp,
      RiskLevel.unknownIp => l.histSignalUnknown,
    };

    Widget tileRow(SignalKind k, String text, {String? trailing}) => SizedBox(
          height: 44,
          child: Row(children: [
            SignalTile(k, size: 28),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: ds.text.body)),
            if (trailing != null)
              Text(trailing, style: ds.text.footnote.copyWith(color: c.label2)),
          ]),
        );

    final body = <Widget>[
      if (atTime != null && !stacked) ...[
        const SizedBox(height: 16),
        SectionHeader(l.histAtTheTime, inset: 0),
        tileRow(atTime.$1, atTime.$2),
      ],
      if (words.isNotEmpty) ...[
        const SizedBox(height: 16),
        SectionHeader(l.histPhrase, inset: 0),
        SmallWells(words: words, wordLabel: (k, w) => l.verifyWordA11y(k, w)),
      ],
      const SizedBox(height: 16),
      EvidenceCells(
        deviceLabel: l.verifyDevice,
        device: device,
        networkLabel: l.verifyNetwork,
        ip: entry.ipAddress.trim().isEmpty ? '—' : entry.ipAddress.trim(),
        stand: stacked,
        history: stacked && atTime != null ? l.histNewIpAtTime : null,
        historyGlyph: AppGlyph.triangleExclamation,
      ),
      if (!stacked) ...[
        const SizedBox(height: 16),
        SectionHeader(l.histFromIpNow, inset: 0),
        RuledRows(children: [
          tileRow(tileFor(nowSignal.level), nowWord,
              trailing: l.histIpCounts(nowSignal.trust.denials, nowSignal.trust.approvals)),
          if (waiting.isNotEmpty)
            NavRow(
              label: l.histWaitingFromIp(waiting.length),
              link: true,
              padding: EdgeInsetsDirectional.zero,
              onTap: () => onOpenWaiting(waiting.first.id),
            ),
        ]),
        const SizedBox(height: 16),
        Text('${ltr(session?.email ?? '')} · ${ltr(host)}',
            style: ds.text.footnote.copyWith(color: c.label2)),
      ],
      if (stacked) ...[
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DsButton.inline(label: l.histWasntMe, onPressed: onWasntMe),
        ),
      ],
    ];

    return ColoredBox(
      color: c.page,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SignalBand(
          level: level,
          word: word,
          reason: reason,
          stand: stacked,
          padding: contentPadding.left,
          semanticLabel: '$word. $reason.',
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: contentPadding,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
          ),
        ),
        if (!stacked && !entry.approved)
          Padding(
            padding: EdgeInsets.fromLTRB(contentPadding.left, 8, contentPadding.right, 8),
            child: DsButton.neutral(label: l.histWasntMe, onPressed: onWasntMe),
          ),
      ]),
    );
  }
}
