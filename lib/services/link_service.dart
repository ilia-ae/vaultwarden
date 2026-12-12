import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's own URL scheme. Only the app's own widgets and Live Activity
/// open it (`widgetURL`, plan DUO-60/64): the scheme is not registered in
/// `CFBundleURLTypes`, so other apps and web pages cannot open it at all.
const String kAppLinkScheme = 'vaultapprover';

/// What an entry from outside the app asks for (plan DUO-58).
enum ExternalEntryTarget {
  /// `vaultapprover://pending`, exactly: open Vault › Pending.
  pending,

  /// Any other URL of the app's scheme (another host, a path, a query, a
  /// request id…): the app is still entered from outside, so it locks, but
  /// nothing is opened or selected.
  none,
}

/// One entry from outside the app, as `SceneDelegate` reported it.
@immutable
class ExternalEntry {
  const ExternalEntry({required this.seq, required this.target});

  /// The native side's counter: a repeated report of the same entry has the
  /// same value and is handled once.
  final int seq;
  final ExternalEntryTarget target;

  @override
  bool operator ==(Object other) =>
      other is ExternalEntry && other.seq == seq && other.target == target;

  @override
  int get hashCode => Object.hash(seq, target);

  @override
  String toString() => 'ExternalEntry($seq, ${target.name})';
}

/// The target of [url], or null when it is not a URL of [kAppLinkScheme].
///
/// The only URL that opens anything is `vaultapprover://pending` (a trailing
/// `/` is tolerated). Never a request id: a link that names a request would
/// let whoever started a login send the victim straight to it (plan stage 7,
/// "what was dropped"). Everything else of the scheme is
/// [ExternalEntryTarget.none].
ExternalEntryTarget? parseAppLink(String url) {
  final Uri uri;
  try {
    uri = Uri.parse(url);
  } on FormatException {
    // Not even a URL; the native side only forwards the app's scheme, so
    // it was meant for the app.
    return url.toLowerCase().startsWith('$kAppLinkScheme:')
        ? ExternalEntryTarget.none
        : null;
  }
  if (uri.scheme.toLowerCase() != kAppLinkScheme) return null;
  final exact = uri.hasAuthority &&
      uri.host.toLowerCase() == 'pending' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      (uri.path.isEmpty || uri.path == '/') &&
      !uri.hasQuery &&
      !uri.hasFragment;
  return exact ? ExternalEntryTarget.pending : ExternalEntryTarget.none;
}

/// The app's end of the native `LinkChannel` (plan DUO-58).
///
/// Flutter's own deep linking is off (`FlutterDeepLinkingEnabled` = false in
/// Info.plist), so no URL ever becomes a Navigator route. `SceneDelegate`
/// takes the URLs of [kAppLinkScheme] (cold start: the scene's connection
/// options; running or suspended: `scene(_:openURLContexts:)`) before the
/// scene becomes active and forwards them here; every other URL (Google
/// sign-in's callback) goes on to the plugins untouched.
///
/// Wire protocol (method channel [channelName], standard codec):
/// - native → Dart `entry {seq, url}`, answered `true` once handled;
/// - Dart → native `take` → the entry the native side could not deliver yet
///   (cold start: before this side listened), or null; it is then gone.
///
/// [entries] is synchronous on purpose: the app locks inside the native
/// call, before the scene's `didBecomeActive` reaches Dart as `resumed`
/// (messages arrive in order), so a "lock timeout not reached" resume can
/// never unlock an entry from outside.
///
/// Nothing ever throws: a missing native side (Android, tests) leaves the
/// stream silent.
class LinkService {
  LinkService({bool? supported})
      : _supported = supported ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  static const channelName = 'com.vaultapprover.app/link';
  static const MethodChannel _channel = MethodChannel(channelName);

  final bool _supported;
  bool _started = false;
  bool _disposed = false;
  int _lastSeq = 0;

  final StreamController<ExternalEntry> _entries =
      StreamController<ExternalEntry>.broadcast(sync: true);

  /// Entries from outside the app, each once, delivered inside the native
  /// call.
  Stream<ExternalEntry> get entries => _entries.stream;

  /// Listens to the native side and collects an entry that arrived before
  /// (cold start). Does nothing off iOS, after [dispose] or when started.
  Future<void> start() async {
    if (!_supported || _started || _disposed) return;
    _started = true;
    _channel.setMethodCallHandler(_onNativeCall);
    try {
      _deliver(await _channel.invokeMethod<Object?>('take'));
    } on MissingPluginException {
      _channel.setMethodCallHandler(null);
    } catch (_) {
      // PlatformException or no binding yet: nothing to collect.
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_started) _channel.setMethodCallHandler(null);
    unawaited(_entries.close());
  }

  Future<Object?> _onNativeCall(MethodCall call) async {
    if (call.method != 'entry') throw MissingPluginException();
    if (_disposed) return false;
    _deliver(call.arguments);
    return true;
  }

  /// Decodes a native report and emits it, unless it was handled already.
  void _deliver(Object? raw) {
    final entry = decode(raw);
    if (entry == null || _disposed) return;
    if (entry.seq <= _lastSeq) return; // a repeated report
    _lastSeq = entry.seq;
    _entries.add(entry);
  }

  /// A native report `{seq, url}` as an [ExternalEntry]; null for anything
  /// else, or for a URL that is not the app's (the native side never sends
  /// one, but nothing else may lock the app).
  static ExternalEntry? decode(Object? raw) {
    if (raw is! Map) return null;
    final seq = raw['seq'];
    final url = raw['url'];
    if (seq is! int || seq <= 0 || url is! String) return null;
    final target = parseAppLink(url);
    if (target == null) return null;
    return ExternalEntry(seq: seq, target: target);
  }
}

/// The app's [LinkService], started on creation (on iOS).
final linkServiceProvider = Provider<LinkService>((ref) {
  final service = LinkService();
  unawaited(service.start());
  ref.onDispose(service.dispose);
  return service;
});

/// Set by an entry from outside that asks for Vault › Pending; the requests
/// screen consumes it (resets it to false) when it is next on screen, which
/// is always after a fresh unlock (plan DUO-58).
final openPendingRequestedProvider = StateProvider<bool>((_) => false);
