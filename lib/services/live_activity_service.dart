import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show settingsServiceProvider;
import '../demo_runtime.dart';
import '../models/auth_request.dart';
import '../models/user_session.dart';
import '../providers/auth_requests_provider.dart';
import '../providers/session_provider.dart';

/// What the one shared "Login requests: N" Live Activity shows (plan DUO-60,
/// iOS): how many requests can still be answered and when the soonest of
/// them runs out. Nothing else.
///
/// A Live Activity appears on system surfaces the app does not control (Lock
/// Screen, Dynamic Island, StandBy, a paired Apple Watch, the Mac menu bar
/// through iPhone Mirroring). So it never carries the fingerprint phrase,
/// an email, an IP address, a server host, a device name or type, or a
/// request id, and it offers no Approve or Deny: a tap only opens the app's
/// pending list (`vaultapprover://pending`).
@immutable
class LiveActivitySnapshot {
  const LiveActivitySnapshot({
    required this.count,
    required this.nearestExpiresAt,
  });

  /// Requests that can still be answered (at least 1).
  final int count;

  /// When the soonest of them leaves its window, on this device's clock.
  final DateTime nearestExpiresAt;

  /// Two snapshots whose expiries differ by no more than this are the same
  /// to the user (the server clock offset moves the instant a little
  /// between polls).
  static const tolerance = Duration(seconds: 2);

  /// The snapshot of [requests] at [now] (the device clock), or null when
  /// none of them can be answered any more. Each request's remaining time
  /// already accounts for the server clock ([AuthRequest.remaining]); the
  /// expiry is rounded to whole seconds.
  static LiveActivitySnapshot? fromRequests(
    Iterable<AuthRequest> requests,
    DateTime now,
  ) {
    var count = 0;
    Duration? nearest;
    for (final request in requests) {
      if (!request.isActionableAt(now)) continue;
      count++;
      final left = request.remaining(now);
      if (nearest == null || left < nearest) nearest = left;
    }
    if (count == 0 || nearest == null) return null;
    final millis = now.add(nearest).millisecondsSinceEpoch;
    return LiveActivitySnapshot(
      count: count,
      nearestExpiresAt: DateTime.fromMillisecondsSinceEpoch(
        (millis / 1000).round() * 1000,
      ),
    );
  }

  /// The `show` arguments: exactly `count` and `nearestExpiresAt`
  /// (milliseconds since the epoch). The native side and the widget
  /// extension's `AuthRequestActivityAttributes.ContentState` have the same
  /// two fields and no others.
  Map<String, Object> toArguments() => {
        'count': count,
        'nearestExpiresAt': nearestExpiresAt.millisecondsSinceEpoch,
      };

  /// Same count, and expiries within [tolerance] of each other.
  bool sameAs(LiveActivitySnapshot other) =>
      count == other.count &&
      nearestExpiresAt.difference(other.nearestExpiresAt).abs() <= tolerance;

  @override
  bool operator ==(Object other) =>
      other is LiveActivitySnapshot &&
      other.count == count &&
      other.nearestExpiresAt == nearestExpiresAt;

  @override
  int get hashCode => Object.hash(count, nearestExpiresAt);

  @override
  String toString() => 'LiveActivitySnapshot($count, $nearestExpiresAt)';
}

/// Why the Live Activity was ended.
enum LiveActivityEndReason {
  /// The setting was turned off.
  disabled,

  /// The runtime tester demo took over (its toggles reset the live state).
  reset,

  /// No session: logged out, the server ended it, or none yet at launch
  /// (which also ends one a previous run of the app left behind).
  signedOut,

  /// The vault key left memory: locked after the lock timeout, by the
  /// owner's "lock when folded" (DUO-57) or at launch before Touch ID.
  locked,

  /// No request can be answered any more.
  empty,
}

/// Dart side of `LiveActivityChannel` (`ios/VaultApprover/LiveActivityChannel.swift`).
///
/// Method channel `com.vaultapprover.app/live_activity`:
/// - `isSupported` → bool;
/// - `show {count, nearestExpiresAt}` → bool: started or updated (false when
///   Live Activities are off in iOS Settings, a start is refused, or the user
///   dismissed it for these requests);
/// - `end {reason}`: ends it at once.
///
/// Only iOS has a native side, and only from iOS 16.1 (ActivityKit): Android
/// never touches the channel, and below 16.1 the handler is missing
/// ([MissingPluginException]), after which the service stays silent.
/// Nothing here ever throws.
class LiveActivityService {
  LiveActivityService({bool? supported, MethodChannel? channel})
      : _platform = supported ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS),
        _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'com.vaultapprover.app/live_activity';

  final bool _platform;
  final MethodChannel _channel;

  /// The native side is missing (iOS below 16.1).
  bool _missing = false;

  /// Whether a native side may exist: iOS, and none reported missing yet.
  bool get mayBeSupported => _platform && !_missing;

  /// Whether this device can show Live Activities at all (iOS 16.1+). Says
  /// nothing about the user's choice in iOS Settings; [show] reports that.
  Future<bool> isSupported() async =>
      await _invoke<bool>('isSupported') ?? false;

  /// Starts the activity or updates the running one. True when it is shown.
  Future<bool> show(LiveActivitySnapshot snapshot) async =>
      await _invoke<bool>('show', snapshot.toArguments()) ?? false;

  /// Ends the activity (if any) at once.
  Future<void> end(LiveActivityEndReason reason) =>
      _invoke<void>('end', <String, Object>{'reason': reason.name});

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    if (!mayBeSupported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      _missing = true;
      return null;
    } catch (_) {
      // PlatformException or an unexpected reply: nothing to show.
      return null;
    }
  }
}

/// The app's [LiveActivityService].
final liveActivityServiceProvider =
    Provider<LiveActivityService>((_) => LiveActivityService());

/// Whether the settings offer the Live Activity switch (iOS 16.1+).
final liveActivitySupportedProvider = FutureProvider<bool>(
  (ref) => ref.watch(liveActivityServiceProvider).isSupported(),
);

/// The "Live Activity" setting; on by default (owner's decision for DUO-61).
/// Persisted in [SettingsService].
final liveActivitiesEnabledProvider =
    NotifierProvider<LiveActivitiesEnabledNotifier, bool>(
  LiveActivitiesEnabledNotifier.new,
);

class LiveActivitiesEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsServiceProvider).liveActivities;

  void set(bool enabled) {
    if (enabled == state) return;
    state = enabled;
    unawaited(ref.read(settingsServiceProvider).setLiveActivities(enabled));
  }
}

/// Keeps the shared Live Activity in step with the app (plan DUO-61):
///
/// - shows it while requests wait, the vault is unlocked and the setting is
///   on, and updates the count and the soonest expiry as the list changes
///   (the system stops the countdown at the expiry and marks it stale);
/// - starts it only while the app is in the foreground (ActivityKit's rule);
///   it then stays when the user leaves the app, which is its purpose;
/// - ends it when no request can be answered any more, on logout or when the
///   server ends the session, when the vault key leaves memory (lock), when
///   the setting is turned off and when the tester demo takes over;
/// - when the app comes back to the foreground, re-reads the list at once,
///   so an activity whose requests ran out meanwhile is updated or ended.
///
/// The pending list is read only while the vault is unlocked, when the
/// requests screen uses it anyway: listening must not start polling a
/// locked session at launch.
///
/// Created by `App` (`ref.watch(liveActivityControllerProvider)`); does
/// nothing where the service has no native side.
class LiveActivityController {
  LiveActivityController(this._ref, this._service) {
    if (!_service.mayBeSupported) return;
    _ref.listen<bool>(liveActivitiesEnabledProvider, (_, __) => _schedule());
    _ref.listen<AsyncValue<UserSession?>>(
      sessionProvider,
      (_, __) => _schedule(),
    );
    _ref.listen<Uint8List?>(userKeyProvider, (_, __) => _schedule());
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _schedule();
  }

  final Ref _ref;
  final LiveActivityService _service;
  AppLifecycleListener? _lifecycle;
  ProviderSubscription<AsyncValue<List<AuthRequest>>>? _requests;
  bool _disposed = false;

  /// The last `show` succeeded: an activity is up.
  bool _shown = false;

  /// The native side may hold something to end: an activity (also one an
  /// earlier run of the app left behind, until the first call after launch)
  /// or the user's dismissal of one, which `end` forgets.
  bool _needsEnd = true;

  /// The snapshot last sent with `show`, whatever the answer was: the same
  /// one is not sent again until it changes or the app resumes.
  LiveActivitySnapshot? _lastSent;

  /// Native calls run one after another, in order.
  Future<void> _queue = Future<void>.value();

  /// Completes when every update scheduled so far has been sent (tests).
  @visibleForTesting
  Future<void> get settled => _queue;

  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _lifecycle = null;
    _requests?.close();
    _requests = null;
  }

  void _onLifecycle(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Back in the foreground: re-check now, and send even an unchanged
    // snapshot (Live Activities may have been turned on meanwhile).
    _lastSent = null;
    _schedule();
  }

  void _schedule() {
    if (_disposed) return;
    _queue = _queue.then((_) => _apply()).catchError((Object _) {});
  }

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  /// Why nothing may be shown right now; null when it may.
  LiveActivityEndReason? _blocked() {
    if (!_ref.read(liveActivitiesEnabledProvider)) {
      return LiveActivityEndReason.disabled;
    }
    if (demoActive) return LiveActivityEndReason.reset;
    if (_ref.read(sessionProvider).valueOrNull == null) {
      return LiveActivityEndReason.signedOut;
    }
    if (_ref.read(userKeyProvider) == null) return LiveActivityEndReason.locked;
    return null;
  }

  Future<void> _apply() async {
    if (_disposed) return;
    final blocked = _blocked();
    if (blocked != null) {
      _requests?.close();
      _requests = null;
      return _end(blocked);
    }
    // Unlocked: follow the list (the requests screen has it built anyway).
    _requests ??= _ref.listen<AsyncValue<List<AuthRequest>>>(
      authRequestsProvider,
      (_, __) => _schedule(),
    );
    // Loading without data, or an error without data: keep what is shown.
    final requests = _requests!.read().valueOrNull;
    if (requests == null) return;
    final now = _ref.read(requestClockProvider)();
    final snapshot = LiveActivitySnapshot.fromRequests(requests, now);
    if (snapshot == null) return _end(LiveActivityEndReason.empty);
    final last = _lastSent;
    if (last != null && last.sameAs(snapshot)) return;
    // ActivityKit starts an activity only from the foreground; a running
    // one can be updated from anywhere.
    if (!_shown && !_foreground) return;
    _lastSent = snapshot;
    _needsEnd = true;
    _shown = await _service.show(snapshot);
  }

  Future<void> _end(LiveActivityEndReason reason) async {
    _lastSent = null;
    _shown = false;
    if (!_needsEnd) return;
    _needsEnd = false;
    await _service.end(reason);
  }
}

/// The app's [LiveActivityController].
final liveActivityControllerProvider = Provider<LiveActivityController>((ref) {
  final controller =
      LiveActivityController(ref, ref.watch(liveActivityServiceProvider));
  ref.onDispose(controller.dispose);
  return controller;
});
