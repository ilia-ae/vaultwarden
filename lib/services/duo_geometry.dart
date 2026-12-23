import 'dart:async';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout/adaptive.dart';

/// The iPhone Duo bridge (plan DUO-29/30): what UIKit knows about the fold,
/// the hinge and the system's vertical bar, which Flutter itself does not
/// report on iOS yet (`MediaQuery.displayFeatures` is empty there,
/// flutter#192515; engine PR #193025 is not merged).
///
/// Talks to `DuoChannel` in `ios/VaultApprover/AppDelegate.swift`, registered
/// on the engine's messenger (not a plugin). The Duo APIs it reads exist from
/// iOS 27.1 on (`UIHingeInteraction`, `UIView.reservedRegions(kind:options:)`,
/// `UITraitCollection.verticalBarEdge`); below that, on every other iPhone or
/// iPad, and on Android (no native side at all) [DuoGeometryService.state]
/// stays `null` and the app lays out exactly as without the bridge.

/// A region of the window that something else has reserved
/// (`UIView.ReservedRegion`): the fold (division) or a camera (occlusion).
@immutable
class DuoRegion {
  const DuoRegion({
    required this.frame,
    this.margins = EdgeInsets.zero,
    required this.active,
  });

  /// The region in window coordinates (logical pt), margins included.
  final Rect frame;

  /// The margins [frame] keeps around the reserved rect for interactive
  /// content.
  final EdgeInsets margins;

  /// Whether the region is in effect now. The fold is inactive while the
  /// phone lies flat and active while it is partially open.
  final bool active;

  /// The reserved rect itself, without the margins.
  Rect get reserved => margins.deflateRect(frame);

  @override
  bool operator ==(Object other) =>
      other is DuoRegion &&
      other.frame == frame &&
      other.margins == margins &&
      other.active == active;

  @override
  int get hashCode => Object.hash(frame, margins, active);

  @override
  String toString() => 'DuoRegion(${_rect(frame)}'
      '${margins == EdgeInsets.zero ? '' : ', margins: $margins'}'
      '${active ? ', active' : ', inactive'})';
}

/// Which of the Duo's displays the window is on, when the screen's size
/// tells (466 × 678 pt outer, 669 × 951 pt inner; either orientation).
enum DuoDisplay { unknown, outer, inner }

/// The `UIScreen` the window's scene is on.
@immutable
class DuoScreenInfo {
  const DuoScreenInfo({
    required this.size,
    required this.scale,
    required this.nativeSize,
    required this.id,
  });

  /// `bounds.size` (logical pt) and `scale`.
  final Size size;
  final double scale;

  /// `nativeBounds.size` (physical px, portrait-up).
  final Size nativeSize;

  /// The `UIScreen` object's identity: it differs between two screens.
  final String id;

  /// [DuoDisplay.outer] or [DuoDisplay.inner] when the size matches one of
  /// the Duo's displays (rendered 1398 × 2034 and 2007 × 2853 px; the inner
  /// panel itself is 1878 × 2670), otherwise [DuoDisplay.unknown].
  DuoDisplay get display {
    bool near(double a, double b) => (a - b).abs() <= 2;
    final pt = size.shortestSide;
    final px = nativeSize.shortestSide;
    if (near(pt, 466) || near(px, 1398)) return DuoDisplay.outer;
    if (near(pt, 669) || near(px, 2007) || near(px, 1878)) {
      return DuoDisplay.inner;
    }
    return DuoDisplay.unknown;
  }

  @override
  bool operator ==(Object other) =>
      other is DuoScreenInfo &&
      other.size == size &&
      other.scale == scale &&
      other.nativeSize == nativeSize &&
      other.id == id;

  @override
  int get hashCode => Object.hash(size, scale, nativeSize, id);

  @override
  String toString() => 'DuoScreenInfo(${display.name}, '
      '${_size(size)} pt @${scale}x, native ${_size(nativeSize)}, id $id)';
}

/// One report of the native bridge.
@immutable
class DuoState {
  const DuoState({
    this.hasHinge = false,
    this.hinge = HingeStatus.unknown,
    this.division = const [],
    this.occlusion = const [],
    this.verticalBarEdge = VerticalBarEdge.unspecified,
    this.systemDirection = TextDirection.ltr,
    this.reduceTransparency = false,
    this.window,
    this.screen,
    this.horizontalSizeClass,
    this.verticalSizeClass,
    this.orientation,
    this.seq = 0,
  });

  /// Whether the view's hierarchy reports a hinge at all
  /// (`UIHingeInteraction.Update.hinge` is non-nil).
  final bool hasHinge;

  /// `UIHinge.status`; [HingeStatus.unknown] without a hinge. The angle is
  /// not reported: Apple's header advises `status` over `angle`, whose rate
  /// and precision are system policy.
  final HingeStatus hinge;

  /// Division regions (the fold), inactive ones included.
  final List<DuoRegion> division;

  /// Occlusion regions (cameras), inactive ones included.
  final List<DuoRegion> occlusion;

  /// `UITraitCollection.verticalBarEdge`.
  final VerticalBarEdge verticalBarEdge;

  /// The SYSTEM's layout direction ([verticalBarEdge] is relative to it):
  /// UIKit's, not the app's in-app locale.
  final TextDirection systemDirection;

  /// `UIAccessibility.isReduceTransparencyEnabled`.
  final bool reduceTransparency;

  /// The Flutter view's bounds (logical pt), which the regions are relative
  /// to; null when the view is not in a window yet.
  final Size? window;

  /// The screen the window is on; null when the view is not in a window.
  final DuoScreenInfo? screen;

  /// `compact` / `regular` / `unspecified`, for diagnostics.
  final String? horizontalSizeClass;
  final String? verticalSizeClass;

  /// The scene's interface orientation, for diagnostics.
  final String? orientation;

  /// The native side's report counter: a report never replaces a newer one.
  final int seq;

  /// The division region that is the fold of this window: one that lies in
  /// the window (an active one first), or null.
  ///
  /// A line counts: while the phone lies flat UIKit reports the division
  /// inactive and zero wide (Apple's kit: "Inactive, zero width"); only a
  /// point (no length either way) is no fold.
  DuoRegion? get foldRegion {
    final bounds = window == null ? null : Offset.zero & window!;
    DuoRegion? found;
    for (final region in division) {
      if (region.frame.width <= 0 && region.frame.height <= 0) continue;
      if (bounds != null && !bounds.overlaps(region.frame)) continue;
      if (region.active) return region;
      found ??= region;
    }
    return found;
  }

  /// [foldRegion]'s frame, a line widened on its zero axis to [kFoldWidth]
  /// centred on it, so the layout's seam and the [DisplayFeature]
  /// ([duoDisplayFeatures]) keep the 40 pt band in flat Spread and Stand
  /// too (R8: dialogs open in one half).
  Rect? get _foldFrame {
    final frame = foldRegion?.frame;
    if (frame == null) return null;
    const half = kFoldWidth / 2;
    if (frame.width <= 0) {
      final x = frame.left;
      return Rect.fromLTRB(x - half, frame.top, x + half, frame.bottom);
    }
    if (frame.height <= 0) {
      final y = frame.top;
      return Rect.fromLTRB(frame.left, y - half, frame.right, y + half);
    }
    return frame;
  }

  /// What the adaptive layout needs ([computeLayout], [AdaptiveScope]).
  DuoGeometry get geometry => DuoGeometry(
        fold: _foldFrame,
        hinge: hinge,
        verticalBarEdge: verticalBarEdge,
        systemDirection: systemDirection,
        // Cameras are there whether or not UIKit calls the region active.
        occlusion: List.unmodifiable([
          for (final region in occlusion)
            if (!region.frame.isEmpty) region.frame,
        ]),
        reduceTransparency: reduceTransparency,
      );

  /// Decodes a report of the native side's `start` reply or `state` call;
  /// null for anything that is not a report (`null`: no Duo APIs, iOS
  /// < 27.1). Malformed fields fall back to their defaults, malformed
  /// regions are dropped.
  static DuoState? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final windowRaw = raw['window'];
    Size? window;
    if (windowRaw is List && windowRaw.length == 2) {
      final w = _num(windowRaw[0]), h = _num(windowRaw[1]);
      if (w != null && h != null && w >= 0 && h >= 0) window = Size(w, h);
    }
    final sizeClass = raw['sizeClass'];
    final hingeName = raw['hinge'];
    return DuoState(
      hasHinge: hingeName is String && hingeName != 'none',
      hinge: switch (hingeName) {
        'closed' => HingeStatus.closed,
        'partiallyOpen' => HingeStatus.halfOpen,
        'fullyOpen' => HingeStatus.flat,
        _ => HingeStatus.unknown,
      },
      division: _regions(raw['division']),
      occlusion: _regions(raw['occlusion']),
      verticalBarEdge: switch (raw['verticalBarEdge']) {
        'leading' => VerticalBarEdge.leading,
        'trailing' => VerticalBarEdge.trailing,
        _ => VerticalBarEdge.unspecified,
      },
      systemDirection: raw['layoutDirection'] == 'rtl'
          ? TextDirection.rtl
          : TextDirection.ltr,
      reduceTransparency: raw['reduceTransparency'] == true,
      window: window,
      screen: _screen(raw['screen']),
      horizontalSizeClass:
          sizeClass is List && sizeClass.length == 2 ? '${sizeClass[0]}' : null,
      verticalSizeClass:
          sizeClass is List && sizeClass.length == 2 ? '${sizeClass[1]}' : null,
      orientation: switch (raw['orientation']) {
        final String o => o,
        _ => null
      },
      seq: raw['seq'] is int ? raw['seq'] as int : 0,
    );
  }

  static double? _num(Object? v) =>
      v is num && v.isFinite ? v.toDouble() : null;

  static List<DuoRegion> _regions(Object? raw) {
    if (raw is! List) return const [];
    final regions = <DuoRegion>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final x = _num(item['x']), y = _num(item['y']);
      final w = _num(item['width']), h = _num(item['height']);
      if (x == null || y == null || w == null || h == null) continue;
      if (w < 0 || h < 0) continue;
      var margins = EdgeInsets.zero;
      final m = item['margins'];
      if (m is List && m.length == 4) {
        final t = _num(m[0]), l = _num(m[1]), b = _num(m[2]), r = _num(m[3]);
        if (t != null && l != null && b != null && r != null) {
          margins = EdgeInsets.fromLTRB(l, t, r, b);
        }
      }
      regions.add(DuoRegion(
        frame: Rect.fromLTWH(x, y, w, h),
        margins: margins,
        active: item['active'] == true,
      ));
    }
    return List.unmodifiable(regions);
  }

  static DuoScreenInfo? _screen(Object? raw) {
    if (raw is! Map) return null;
    final w = _num(raw['width']), h = _num(raw['height']);
    if (w == null || h == null) return null;
    return DuoScreenInfo(
      size: Size(w, h),
      scale: _num(raw['scale']) ?? 0,
      nativeSize:
          Size(_num(raw['nativeWidth']) ?? 0, _num(raw['nativeHeight']) ?? 0),
      id: '${raw['id'] ?? ''}',
    );
  }

  /// Equal reports ignore [seq]: a re-sent report changes nothing.
  @override
  bool operator ==(Object other) =>
      other is DuoState &&
      other.hasHinge == hasHinge &&
      other.hinge == hinge &&
      listEquals(other.division, division) &&
      listEquals(other.occlusion, occlusion) &&
      other.verticalBarEdge == verticalBarEdge &&
      other.systemDirection == systemDirection &&
      other.reduceTransparency == reduceTransparency &&
      other.window == window &&
      other.screen == screen &&
      other.horizontalSizeClass == horizontalSizeClass &&
      other.verticalSizeClass == verticalSizeClass &&
      other.orientation == orientation;

  @override
  int get hashCode => Object.hash(
        hasHinge,
        hinge,
        Object.hashAll(division),
        Object.hashAll(occlusion),
        verticalBarEdge,
        systemDirection,
        reduceTransparency,
        window,
        screen,
        horizontalSizeClass,
        verticalSizeClass,
        orientation,
      );

  @override
  String toString() => 'DuoState(hinge: ${hasHinge ? hinge.name : 'none'}, '
      'division: $division, occlusion: $occlusion, '
      'verticalBarEdge: ${verticalBarEdge.name} (${systemDirection.name}), '
      'reduceTransparency: $reduceTransparency, '
      'window: ${window == null ? null : _size(window!)}, screen: $screen, '
      'sizeClass: $horizontalSizeClass/$verticalSizeClass, '
      'orientation: $orientation, seq: $seq)';
}

String _n(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
String _size(Size s) => '${_n(s.width)}×${_n(s.height)}';
String _rect(Rect r) =>
    '${_n(r.left)},${_n(r.top)} ${_n(r.width)}×${_n(r.height)}';

/// A UIKit scene lifecycle callback the native side forwarded
/// (`SceneDelegate`), only while the diagnostics probe is on
/// ([duoProbeEnabled]).
@immutable
class DuoSceneEvent {
  const DuoSceneEvent({
    required this.name,
    required this.nativeTime,
    required this.receivedAt,
    this.activationState,
  });

  /// `willResignActive`, `didBecomeActive`, `didEnterBackground` or
  /// `willEnterForeground`.
  final String name;

  /// When UIKit called it (native clock), and when Dart got it.
  final DateTime? nativeTime;
  final DateTime receivedAt;

  /// The scene's `activationState` at that moment.
  final String? activationState;

  static DuoSceneEvent? fromMap(Object? raw, DateTime receivedAt) {
    if (raw is! Map) return null;
    final name = raw['event'];
    if (name is! String || name.isEmpty) return null;
    final t = raw['time'];
    return DuoSceneEvent(
      name: name,
      nativeTime: t is num && t.isFinite
          ? DateTime.fromMillisecondsSinceEpoch(t.round())
          : null,
      receivedAt: receivedAt,
      activationState: switch (raw['state']) { final String s => s, _ => null },
    );
  }

  @override
  String toString() => 'DuoSceneEvent($name, state: $activationState, '
      'native: ${nativeTime?.toIso8601String()})';
}

/// The fold as a [DisplayFeature] for a window of [size] (plan DUO-30), so
/// dialogs, sheets and menus ([DisplayFeatureSubScreen]) keep off it; empty
/// without a fold in the window.
///
/// The fold is reported while the phone lies flat too (state
/// [DisplayFeatureState.postureFlat]): its 40 pt still divides the panes
/// ([computeLayout]'s seam does not move between flat and half-open, HIG:
/// small rearrangements only), so a dialog keeps its side instead of
/// jumping across the fold when the hinge moves. UIKit reports that flat
/// division as a zero-width line; [DuoState.geometry] has already widened
/// it to [kFoldWidth], because [DisplayFeatureSubScreen] ignores a
/// feature without area unless it is half-open.
List<DisplayFeature> duoDisplayFeatures(DuoGeometry? geometry, Size size) {
  final fold = geometry?.fold;
  if (fold == null || fold.isEmpty) return const [];
  final window = Offset.zero & size;
  if (!window.overlaps(fold)) return const [];
  return [
    DisplayFeature(
      bounds: fold.intersect(window),
      type: DisplayFeatureType.fold,
      state: switch (geometry!.hinge) {
        HingeStatus.halfOpen => DisplayFeatureState.postureHalfOpened,
        HingeStatus.flat => DisplayFeatureState.postureFlat,
        HingeStatus.unknown ||
        HingeStatus.closed =>
          DisplayFeatureState.unknown,
      },
    ),
  ];
}

/// Adds the bridge's fold to [MediaQueryData.displayFeatures] below it,
/// unless the engine already reports display features of its own (then the
/// engine wins: this stops mattering once flutter PR #193025 lands).
///
/// Always one [MediaQuery] between [child] and the tree above, with or
/// without a fold, so the subtree keeps its state when the fold comes and
/// goes (folding, unfolding, Split View).
class DuoDisplayFeatures extends StatelessWidget {
  const DuoDisplayFeatures({
    super.key,
    required this.geometry,
    required this.child,
  });

  final ValueListenable<DuoGeometry?> geometry;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DuoGeometry?>(
        valueListenable: geometry,
        child: child,
        builder: (context, duo, child) {
          final data = MediaQuery.of(context);
          final features = data.displayFeatures.isNotEmpty
              ? data.displayFeatures
              : duoDisplayFeatures(duo, data.size);
          return MediaQuery(
            data: data.copyWith(displayFeatures: features),
            child: child!,
          );
        },
      );
}

/// The app's end of the native `DuoChannel`.
///
/// Wire protocol (method channel [channelName], standard codec):
/// - Dart → native `start {sceneEvents: bool}` → the current report, or
///   `null` below iOS 27.1. The native side then pushes `state` whenever
///   the hinge, the traits, the reserved regions or the view's bounds
///   change (UIKit has no change notification for reserved regions, so it
///   re-reads them on every hinge, trait and layout change), and, with
///   `sceneEvents`, every scene lifecycle callback as `scene`.
/// - Dart → native `sceneEvents {enabled: bool}`: scene events on or off
///   while started ([setSceneEvents]).
/// - Dart → native `stop`.
/// - Dart → native `isTestFlight` → bool, on every iOS version
///   ([isTestFlight]).
/// - native → Dart `state {seq, hinge, division, occlusion, verticalBarEdge,
///   layoutDirection, reduceTransparency, window, screen, sizeClass,
///   orientation}` (see [DuoState.fromMap]).
/// - native → Dart `scene {event, time, state}` (see [DuoSceneEvent]).
///
/// Nothing ever throws: a missing native side ([MissingPluginException],
/// Android) or a failed call leaves [state] `null`.
///
/// ## Widget tests
///
/// Tests run as Android by default, where the service never touches the
/// channel. Under an iOS [TargetPlatformVariant], mock [channelName] (or
/// pass `supported: false`) and send native calls with
/// `TestDefaultBinaryMessenger.handlePlatformMessage`.
class DuoGeometryService {
  DuoGeometryService({bool? supported, bool sceneEvents = false})
      : _sceneEvents = sceneEvents,
        _supported = supported ?? _onIOS;

  static const channelName = 'com.vaultapprover.app/duo';
  static const MethodChannel _channel = MethodChannel(channelName);

  static bool get _onIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Asks the native side whether this is a TestFlight install (`true` only
  /// for an iOS app with a sandbox App Store receipt: TestFlight, or a build
  /// installed from Xcode; never an App Store install). False off iOS
  /// ([supported], by default: on iOS), without a native side
  /// ([MissingPluginException]), on any error and after [timeout]. Never
  /// throws.
  static Future<bool> isTestFlight({
    bool? supported,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    if (!(supported ?? _onIOS)) return false;
    try {
      final reply = await _channel
          .invokeMethod<Object?>('isTestFlight')
          .timeout(timeout, onTimeout: () => false);
      return reply == true;
    } catch (_) {
      // MissingPluginException (no native side), PlatformException, or no
      // binding yet.
      return false;
    }
  }

  /// Whether the native side forwards scene lifecycle events
  /// ([sceneEventStream]); only while the diagnostics probe is on
  /// ([duoProbeEnabled]), see [setSceneEvents].
  bool get sceneEvents => _sceneEvents;
  bool _sceneEvents;

  final bool _supported;
  bool _started = false;
  bool _disposed = false;
  bool _ownsHandler = false;

  /// The newest report's [DuoState.seq] so far.
  int _seq = -1;

  final ValueNotifier<DuoState?> _state = ValueNotifier<DuoState?>(null);
  final ValueNotifier<DuoGeometry?> _geometry =
      ValueNotifier<DuoGeometry?>(null);

  /// Synchronous on purpose: the probe must record a scene callback while
  /// the native call is still running, i.e. before `SceneDelegate` calls
  /// `super` and Flutter's own lifecycle message follows. An asynchronous
  /// stream would deliver it only after that message (DUO-04 compares
  /// exactly this order and timing).
  final StreamController<DuoSceneEvent> _scene =
      StreamController<DuoSceneEvent>.broadcast(sync: true);

  /// The bridge's last report; null without one (no Duo APIs, no native
  /// side, not started).
  ValueListenable<DuoState?> get state => _state;

  /// [state]'s layout part; notifies only when that changes.
  ValueListenable<DuoGeometry?> get geometry => _geometry;

  /// Scene lifecycle callbacks, when started with [sceneEvents]. Delivered
  /// synchronously, inside the native call.
  Stream<DuoSceneEvent> get sceneEventStream => _scene.stream;

  /// Asks the native side for reports. Does nothing off iOS, after
  /// [dispose] or when already started.
  Future<void> start() async {
    if (!_supported || _started || _disposed) return;
    _started = true;
    _channel.setMethodCallHandler(_onNativeCall);
    _ownsHandler = true;
    try {
      final raw = await _channel.invokeMethod<Object?>(
          'start', <String, Object>{'sceneEvents': sceneEvents});
      _apply(DuoState.fromMap(raw));
    } on MissingPluginException {
      // No native side: stay without a bridge.
      _releaseHandler();
    } catch (_) {
      // PlatformException, an unexpected reply, or no binding yet.
    }
  }

  /// Turns the forwarding of scene lifecycle events on or off; a started
  /// native side hears about it at once (`sceneEvents {enabled}`), a later
  /// [start] asks for the new value.
  void setSceneEvents(bool on) {
    if (_disposed || _sceneEvents == on) return;
    _sceneEvents = on;
    if (!_started || !_ownsHandler) return;
    unawaited(_channel.invokeMethod<void>('sceneEvents', <String, Object>{
      'enabled': on
    }).then<void>((_) {}, onError: (Object _) {}));
  }

  /// Stops the native reports and forgets the last one ([state] → null).
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_started && _ownsHandler) {
      _releaseHandler();
      unawaited(_channel
          .invokeMethod<void>('stop')
          .then<void>((_) {}, onError: (Object _) {}));
    }
    _state.dispose();
    _geometry.dispose();
    unawaited(_scene.close());
  }

  void _releaseHandler() {
    if (!_ownsHandler) return;
    _ownsHandler = false;
    _channel.setMethodCallHandler(null);
  }

  void _apply(DuoState? next) {
    if (_disposed) return;
    if (next != null) {
      // A late `start` reply never replaces a newer pushed report.
      if (next.seq < _seq) return;
      _seq = next.seq;
    }
    _state.value = next;
    _geometry.value = next?.geometry;
  }

  Future<Object?> _onNativeCall(MethodCall call) async {
    if (_disposed) return null;
    switch (call.method) {
      case 'state':
        final next = DuoState.fromMap(call.arguments);
        // A malformed push keeps the last good report.
        if (next != null) _apply(next);
      case 'scene':
        final event = DuoSceneEvent.fromMap(call.arguments, DateTime.now());
        if (event != null && !_scene.isClosed) _scene.add(event);
      default:
        throw MissingPluginException();
    }
    return null;
  }
}

/// Tells when the iPhone Duo is closed (plan DUO-56/57): `UIHinge.status`
/// reaching `closed` after it was last known open (`partiallyOpen` or
/// `fullyOpen`).
///
/// `unknown` is no news: it neither fires nor forgets the last known
/// posture, so a closing that passes through `unknown` still counts, and an
/// `unknown` → `closed` start (the app launched or came back with the phone
/// already closed) does not. Reports without a hinge, `null` reports (no
/// bridge) and further `closed` reports never fire.
class PhoneClosedDetector {
  HingeStatus? _lastKnown;

  /// Feeds the next report; true exactly when it closes the phone.
  bool feed(DuoState? report) {
    if (report == null || !report.hasHinge) return false;
    final hinge = report.hinge;
    if (hinge == HingeStatus.unknown) return false;
    final wasOpen =
        _lastKnown == HingeStatus.halfOpen || _lastKnown == HingeStatus.flat;
    _lastKnown = hinge;
    return hinge == HingeStatus.closed && wasOpen;
  }
}

/// Calls [onClosed] each time [state] reports the phone being closed (see
/// [PhoneClosedDetector]), starting from its current report. Returns the
/// function that stops listening.
VoidCallback listenForPhoneClosed(
  ValueListenable<DuoState?> state,
  VoidCallback onClosed,
) {
  final detector = PhoneClosedDetector()..feed(state.value);
  void check() {
    if (detector.feed(state.value)) onClosed();
  }

  state.addListener(check);
  return () {
    try {
      state.removeListener(check);
    } catch (_) {
      // The service (and its notifier) was disposed first.
    }
  };
}

/// The iPhone Duo diagnostics probe (plan DUO-04, `lib/debug/duo_probe.dart`)
/// is compiled in: `--dart-define=DUO_PROBE=1` (or `=true`) on a debug or
/// profile build. Never in a release build: there only a TestFlight install
/// turns the probe on, at run time ([duoProbeEnabled]).
///
/// (`bool.fromEnvironment` would read `DUO_PROBE=1` as false: it accepts
/// only `true`.)
const bool kDuoProbe =
    !kReleaseMode && (_probeDefine == '1' || _probeDefine == 'true');
const String _probeDefine = String.fromEnvironment('DUO_PROBE');

/// Whether the diagnostics probe is on in this run: in the DUO_PROBE build
/// ([kDuoProbe]) and in a release build installed from TestFlight, decided
/// once before `runApp` ([initDuoProbe]). Off in App Store installs, on
/// Android and, by default, in tests; then the app is exactly as without
/// the probe (no probe widget, no gesture, no scene events).
///
/// The App, [DuoProbe.toggle] and the Duo bridge's scene events follow
/// it; tests that turn it on must turn it off again.
final ValueNotifier<bool> duoProbeEnabled = ValueNotifier<bool>(kDuoProbe);

/// Decides [duoProbeEnabled] (call once, before `runApp`): on in the
/// DUO_PROBE build, or in a [releaseBuild] whose native side reports a
/// TestFlight install ([DuoGeometryService.isTestFlight]). A debug or
/// profile build never asks: a build run from Xcode also carries a sandbox
/// receipt, and there the define stays the only switch. Returns the value.
Future<bool> initDuoProbe({
  bool releaseBuild = kReleaseMode,
  bool? supported,
}) async {
  final enabled = kDuoProbe ||
      (releaseBuild &&
          await DuoGeometryService.isTestFlight(supported: supported));
  duoProbeEnabled.value = enabled;
  return enabled;
}

/// The app's [DuoGeometryService], started on creation (on iOS) and disposed
/// with its container. Scene events are forwarded only while the probe is
/// on ([duoProbeEnabled]).
final duoGeometryServiceProvider = Provider<DuoGeometryService>((ref) {
  final service = DuoGeometryService(sceneEvents: duoProbeEnabled.value);
  void followProbe() => service.setSceneEvents(duoProbeEnabled.value);
  duoProbeEnabled.addListener(followProbe);
  unawaited(service.start());
  ref.onDispose(() {
    duoProbeEnabled.removeListener(followProbe);
    service.dispose();
  });
  return service;
});
