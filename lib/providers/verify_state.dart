// State of the decision surface that must outlive layout switches (DESIGN.md
// §8.2): the selected request, the word to type per request, and what the
// signal grammar derives from history (§3.2).
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show settingsServiceProvider;
import '../models/auth_request.dart';
import '../models/risk.dart';
import '../services/settings_service.dart';
import 'auth_requests_provider.dart';

/// The request open in Verify (compact) or selected on the spread / Stand.
/// Lives above the layout switch so fold, unfold and rotation keep it.
/// Nothing is auto-selected when 2+ are pending (R9, §8.1).
final selectedRequestIdProvider = StateProvider<String?>((_) => null);

/// The last pending list seen, so a selected request that vanished can be
/// shown as "No longer pending" in place (no auto-advance, R9).
final lastSeenRequestsProvider = StateProvider<Map<String, AuthRequest>>(
  (_) => const {},
);

/// Which word (1–5) each request asks to type: chosen once at random per
/// request and kept across fold, rotate and relaunch (§5.6).
final wordIndexProvider =
    StateNotifierProvider<WordIndexNotifier, Map<String, int>>((ref) {
  final settings = ref.watch(settingsServiceProvider);
  return WordIndexNotifier(settings);
});

class WordIndexNotifier extends StateNotifier<Map<String, int>> {
  WordIndexNotifier(SettingsService settings, {Random? random})
      : _settings = settings,
        _random = random ?? Random.secure(),
        super(_decode(settings.wordIndexes));

  /// A fixed, in-memory map (the demo's §7 words); never persisted.
  WordIndexNotifier.fixed(super.indexes)
      : _settings = null,
        _random = Random(1);

  final SettingsService? _settings;
  final Random _random;

  static Map<String, int> _decode(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const {};
      return {
        for (final e in m.entries)
          if (e.value is int && (e.value as int) >= 1 && (e.value as int) <= 5)
            e.key.toString(): e.value as int,
      };
    } catch (_) {
      return const {};
    }
  }

  /// The 1-based word index for [requestId], choosing it on first use.
  int indexFor(String requestId, {int wordCount = 5}) {
    final known = state[requestId];
    if (known != null && known <= wordCount) return known;
    final n = 1 + _random.nextInt(wordCount < 1 ? 1 : wordCount);
    state = {...state, requestId: n};
    _save();
    return n;
  }

  /// Forgets requests that are no longer pending.
  void keepOnly(Iterable<String> pendingIds) {
    final keep = pendingIds.toSet();
    if (state.keys.every(keep.contains)) return;
    state = {
      for (final e in state.entries)
        if (keep.contains(e.key)) e.key: e.value,
    };
    _save();
  }

  void _save() => _settings?.setWordIndexes(jsonEncode(state));
}

/// Ticks once a second while a countdown is on screen (rows, Verify).
final secondTickProvider = StreamProvider.autoDispose<int>(
  (ref) => Stream<int>.periodic(const Duration(seconds: 1), (i) => i),
);

/// The local clock for history-derived signals (tests pin it).
final signalClockProvider = Provider<DateTime Function()>(
  (ref) => ref.watch(requestClockProvider),
);

/// The signal of a request from local history.
RequestSignal requestSignal(Ref ref, AuthRequest r) =>
    signalFor(r, ref.watch(historyProvider));

/// ≥ 3 denies in the last 10 minutes (§3.2 "Account"). Recomputed when
/// history changes; the screen re-reads it on its own ticks.
final accountAlertProvider = Provider<bool>((ref) {
  final history = ref.watch(historyProvider);
  final now = ref.watch(signalClockProvider)();
  return accountAlertAt(history, now);
});

/// "Last 7 days · …" on the empty Requests screen (A1 #8).
final weeklyStatsProvider = Provider<WeeklyStats>((ref) {
  final history = ref.watch(historyProvider);
  return weeklyStats(history, ref.watch(signalClockProvider)());
});

/// Whether Verify of [r] must ask for word N first.
bool typeWordRequired(Ref ref, AuthRequest r, int pendingCount) =>
    needsTypeWord(
      signal: requestSignal(ref, r),
      pendingCount: pendingCount,
      accountAlert: ref.watch(accountAlertProvider),
    );
