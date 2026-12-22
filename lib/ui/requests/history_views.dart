// History (DESIGN.md §9 B09, B35, B43, B52): the list with its filter, and
// the detail of one answered request ("at the time" vs "now").
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../layout/adaptive.dart' show AdaptiveScope;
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

final historyFilterProvider =
    StateProvider<HistoryFilter>((_) => HistoryFilter.all);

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
    final now = ref.watch(signalClockProvider)();
    // What History keeps on this phone: the retention window (older
    // entries leave the list; the stored list drops them on its next load).
    final from = now.subtract(HistoryNotifier.retention);
    final history = ref
        .watch(historyProvider)
        .where((e) => e.respondedAt.isAfter(from) && _matches(e, filter))
        .toList();
    final locale = Localizations.localeOf(context).toLanguageTag();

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

    // Between the filter and a group, and between groups: 24 on the
    // iPhone (B09), 16 on the Duo's frames (B35, B43, B52). The filter is
    // laid out 44 tall around its 32 track; the gaps are measured from the
    // track.
    final layout = AdaptiveScope.maybeOf(context);
    final phone =
        layout == null || FrameGeometry.of(layout).frame == UiFrame.phone;
    final groupGap = phone ? 24.0 : 16.0;
    const m = DsSegmented.margin;

    return ListView(
      padding: padding,
      children: [
        if (header != null) ...[header!, const SizedBox(height: 12 - m)],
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
          const SizedBox(height: 40 - m),
          StatusFace(
            tile: const SignalTile(SignalKind.time, size: 48),
            title: l.histEmpty,
          ),
        ],
        for (final (i, g) in groups.entries.indexed) ...[
          SizedBox(height: i == 0 ? groupGap - m : groupGap),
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
    final today =
        t.year == now.year && t.month == now.month && t.day == now.day;
    final when = today
        ? l.histTodayAt(DateFormat.Hm(locale).format(t))
        : DateFormat.MMMd(locale).add_Hm().format(t);
    final secs = entry.expired ? null : entry.responseTime.inSeconds;
    final reason = secs == null || secs < 0 || secs > 3600
        ? when
        : '$when · ${l.histAnsweredIn(secs)}';
    String sentence(String s) => s.endsWith('.') ? s : '$s.';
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
    final pending = ref.watch(answerableRequestsProvider);
    final waiting = pending
        .where((r) =>
            r.requestIpAddress.trim().isNotEmpty &&
            r.requestIpAddress.trim().toLowerCase() ==
                entry.ipAddress.trim().toLowerCase())
        .toList();
    final words = phraseWords(entry.fingerprint);
    final session = ref.watch(sessionProvider).valueOrNull;
    final host =
        session == null ? '' : Uri.tryParse(session.serverUrl)?.host ?? '';
    final device = deviceTitle(l, entry.deviceType, entry.deviceTypeValue);

    final nowWord = switch (nowSignal.level) {
      RiskLevel.seenBefore => l.histSignalSeen,
      RiskLevel.deniedBefore => l.histSignalDenied,
      RiskLevel.newIp => l.bandNewIp,
      RiskLevel.unknownIp => l.histSignalUnknown,
    };

    // The level word in `headline` and its colour, the rest `label2`
    // (B43); a ruled row that grows with its text (no fixed height, nothing
    // cut at large sizes).
    Color tone(SignalKind k) => switch (k) {
          SignalKind.caution => c.caution,
          SignalKind.danger => c.danger,
          _ => c.label,
        };
    Widget signalRow(SignalKind k, Widget text) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DsSize.hit),
          child: Row(children: [
            SignalTile(k, size: 28),
            const SizedBox(width: 12),
            Expanded(child: text),
          ]),
        );
    // "New IP · first sign-in from this IP": the level, then its reason.
    Widget atTimeText(SignalKind k, String text) {
      final cut = text.indexOf(' · ');
      final head = cut < 0 ? text : text.substring(0, cut);
      final rest = cut < 0 ? '' : text.substring(cut);
      // A span's own style replaces the family list it inherits: both runs
      // carry the ambient family explicitly.
      final base = DefaultTextStyle.of(context).style;
      return Text.rich(
          TextSpan(children: [
            TextSpan(
                text: head,
                style: base.merge(ds.text.headline.copyWith(color: tone(k)))),
            if (rest.isNotEmpty) TextSpan(text: rest),
          ]),
          style: ds.text.subhead.copyWith(color: c.label2));
    }

    // B43: a rule under the section header, between the rows and under the
    // last one.
    Widget ruled(List<Widget> rows) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [const Hairline(), RuledRows(children: rows), const Hairline()],
        );

    final body = <Widget>[
      if (atTime != null && !stacked) ...[
        const SizedBox(height: 16),
        SectionHeader(l.histAtTheTime, inset: 0),
        ruled([
          signalRow(atTime.$1, atTimeText(atTime.$1, atTime.$2)),
        ]),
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
        deviceGlyph: deviceGlyph(entry.deviceType, entry.deviceTypeValue),
        networkLabel: l.verifyNetwork,
        ip: entry.ipAddress.trim().isEmpty ? '—' : entry.ipAddress.trim(),
        stand: stacked,
        // Stand: the third cell tells the signal the entry had.
        history: stacked && atTime != null
            ? (entry.signal == 'newIp' ? l.histNewIpAtTime : atTime.$2)
            : null,
        historyGlyph: atTime?.$1.glyph ?? AppGlyph.clock,
        historyTone: atTime == null
            ? null
            : switch (atTime.$1) {
                SignalKind.caution || SignalKind.danger => tone(atTime.$1),
                _ => null,
              },
      ),
      if (!stacked) ...[
        const SizedBox(height: 16),
        SectionHeader(l.histFromIpNow, inset: 0),
        ruled([
          signalRow(
            tileFor(nowSignal.level),
            // The level word leading, its counts trailing on the same line
            // (B43); at large sizes the counts wrap under the word (the row
            // grows, nothing is cut).
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(nowWord,
                    style: ds.text.headline
                        .copyWith(color: tone(tileFor(nowSignal.level)))),
                Text(
                    l.histIpCounts(
                        nowSignal.trust.denials, nowSignal.trust.approvals),
                    style: ds.text.subhead.copyWith(color: c.label2)),
              ],
            ),
          ),
          if (waiting.isNotEmpty)
            NavRow(
              label: l.histWaitingFromIpN(waiting.length),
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

    // "This wasn't me…" for every entry: an approved sign-in that was not
    // yours is the case that needs it most. 8 above the safe area (the
    // iPhone's home indicator stays clear).
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ColoredBox(
      color: c.page,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SignalBand(
          level: level,
          word: word,
          reason: reason,
          stand: stacked,
          padding: contentPadding.left,
          semanticLabel: '${sentence(word)} ${sentence(reason)}',
        ),
        Expanded(
          child: stacked
              ? SingleChildScrollView(
                  padding: contentPadding,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: body),
                )
              // "This wasn't me…" sits at the bottom of the page (B43), or
              // after the content when the content is longer than the page
              // (large text): it never covers the account line.
              : LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: contentPadding,
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: body),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(contentPadding.left,
                                16, contentPadding.right, 8 + bottomInset),
                            child: DsButton.neutral(
                                label: l.histWasntMe, onPressed: onWasntMe),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ]),
    );
  }
}
