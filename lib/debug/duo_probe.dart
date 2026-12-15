import 'dart:async';
import 'dart:collection';
import 'dart:ui' show DisplayFeature;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../layout/adaptive.dart';
import '../services/duo_geometry.dart';
import '../theme/app_tokens.dart';
import '../widgets/control_id.dart';

export '../services/duo_geometry.dart'
    show duoProbeEnabled, initDuoProbe, kDuoProbe;

/// The iPhone Duo diagnostics probe (plan DUO-04), built into the app and
/// switched on at run time ([duoProbeEnabled]): with
/// `--dart-define=DUO_PROBE=1` on a debug or profile build ([kDuoProbe]),
/// or in a release build installed from TestFlight (asked once before
/// `runApp`, [initDuoProbe]). Every use sits behind that switch, so an App
/// Store install, Android and tests (by default) behave exactly as without
/// the probe: no probe widget, no gesture, no scene events.
///
/// It records geometry and lifecycle only, never app data: no text the
/// user typed or sees, no keys, tokens, PINs or server names; taps are
/// recorded only by position and only in the safe-area insets.
///
/// It records, with timestamps, every change of:
/// - the window's [MediaQuery]: size, padding, viewPadding, viewInsets,
///   display features, both as the app sees them (with the bridge's fold,
///   [DuoDisplayFeatures]) and as the engine reports them (does Flutter
///   know the fold itself yet, flutter PR #193025?);
/// - [AppLifecycleState] transitions (with the time since the previous one);
/// - the native scene callbacks `SceneDelegate` forwards over the Duo
///   channel (willResignActive, didBecomeActive, didEnterBackground,
///   willEnterForeground), with their native time;
/// - the bridge's reports ([DuoState]): hinge status, reserved regions,
///   vertical bar edge, Reduce Transparency, size classes, orientation and
///   the screen (outer or inner display, and its identity);
/// - taps that land in the safe-area insets (do they reach the app beside
///   the system's vertical bar?).
///
/// Each record goes to [debugPrint] (prefix `[duo-probe]`) and to an
/// in-memory ring buffer ([DuoProbe.log]). Touch the screen with three
/// fingers at once (any screen: setup, lock, requests; the touch never
/// reaches the app) or long-press the requests screen's top bar title to
/// show or hide an opaque overlay with the current values, the log and a
/// Copy button.

/// One record of the probe's log.
@immutable
class DuoProbeEntry {
  const DuoProbeEntry(this.time, this.category, this.message);

  final DateTime time;
  final String category;
  final String message;

  /// `HH:MM:SS.mmm [category] message`, local time.
  String format() => '${_clock(time)} [$category] $message';

  @override
  String toString() => format();
}

String _two(int v) => v.toString().padLeft(2, '0');

String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}:'
    '${_two(t.second)}.${t.millisecond.toString().padLeft(3, '0')}';

/// The probe's ring buffer: the newest [capacity] records.
class DuoProbeLog extends ChangeNotifier {
  DuoProbeLog({
    this.capacity = 500,
    this.echo = true,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final int capacity;

  /// Also print every record with [debugPrint].
  final bool echo;
  final DateTime Function() _now;

  final ListQueue<DuoProbeEntry> _entries = ListQueue<DuoProbeEntry>();
  int _dropped = 0;
  bool _notifyScheduled = false;
  bool _disposed = false;

  /// The records, oldest first.
  List<DuoProbeEntry> get entries => List.unmodifiable(_entries);

  /// How many old records the buffer has let go.
  int get dropped => _dropped;

  /// Appends a record stamped [at] (default: now).
  void add(String category, String message, {DateTime? at}) {
    final entry = DuoProbeEntry(at ?? _now(), category, message);
    _entries.addLast(entry);
    while (_entries.length > capacity) {
      _entries.removeFirst();
      _dropped++;
    }
    if (echo) debugPrint('[duo-probe] ${entry.format()}');
    _scheduleNotify();
  }

  void clear() {
    _entries.clear();
    _dropped = 0;
    _scheduleNotify();
  }

  /// The whole buffer as text, oldest first.
  String dump() => [
        if (_dropped > 0) '… $_dropped older records dropped',
        for (final e in _entries) e.format(),
      ].join('\n');

  /// Records arrive mid-build (metrics are read in didChangeDependencies),
  /// so listeners hear about them once the current frame is done.
  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The app-wide probe state.
abstract final class DuoProbe {
  static final DuoProbeLog log = DuoProbeLog();

  /// Whether the overlay is shown.
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(false);

  /// Shows or hides the overlay; nothing while the probe is off
  /// ([duoProbeEnabled]).
  static void toggle() {
    if (!duoProbeEnabled.value) return;
    visible.value = !visible.value;
  }
}

String _n(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
String _size(Size s) => '${_n(s.width)}×${_n(s.height)}';
String _insets(EdgeInsets e) =>
    'L${_n(e.left)} T${_n(e.top)} R${_n(e.right)} B${_n(e.bottom)}';
String _rect(Rect r) =>
    '${_n(r.left)},${_n(r.top)} ${_n(r.width)}×${_n(r.height)}';
String _regions(List<DuoRegion> regions) => regions.isEmpty
    ? 'none'
    : regions
        .map((r) => '${_rect(r.frame)} ${r.active ? 'active' : 'inactive'}'
            '${r.margins == EdgeInsets.zero ? '' : ' m(${_insets(r.margins)})'}')
        .join('; ');
String _features(List<DisplayFeature> features) => features.isEmpty
    ? 'none'
    : features
        .map((f) => '${f.type.name}/${f.state.name} ${_rect(f.bounds)}')
        .join('; ');

/// `UIHinge.Status` as UIKit names it, so the probe's records read like
/// the SDK.
String _uikitHinge(HingeStatus status) => switch (status) {
      HingeStatus.unknown => 'unknown',
      HingeStatus.closed => 'closed',
      HingeStatus.halfOpen => 'partiallyOpen',
      HingeStatus.flat => 'fullyOpen',
    };

/// The values the probe tracks in a report, by name.
Map<String, String> _stateFields(DuoState? s) => s == null
    ? const {'bridge': 'none (no Duo APIs, no native side, or not started)'}
    : {
        'hinge': s.hasHinge ? _uikitHinge(s.hinge) : 'none',
        'division': _regions(s.division),
        'occlusion': _regions(s.occlusion),
        'verticalBarEdge':
            '${s.verticalBarEdge.name} (system ${s.systemDirection.name})',
        'reduceTransparency': '${s.reduceTransparency}',
        'window': s.window == null ? 'none' : _size(s.window!),
        'screen': s.screen == null
            ? 'none'
            : '${s.screen!.display.name} ${_size(s.screen!.size)} pt '
                '@${_n(s.screen!.scale)}x '
                'native ${_size(s.screen!.nativeSize)} id ${s.screen!.id}',
        'sizeClass': '${s.horizontalSizeClass}/${s.verticalSizeClass}',
        'orientation': '${s.orientation}',
      };

/// The [MediaQuery] values the probe tracks, by name. [m] is what the app's
/// routes see; [engine] is the view's raw metrics, before the bridge adds
/// the fold.
Map<String, String> _metricFields(MediaQueryData m, MediaQueryData engine) => {
      'size': _size(m.size),
      'padding': _insets(m.padding),
      'viewPadding': _insets(m.viewPadding),
      'viewInsets': _insets(m.viewInsets),
      'appDisplayFeatures': _features(m.displayFeatures),
      'engineDisplayFeatures': _features(engine.displayFeatures),
      'dpr': _n(m.devicePixelRatio),
    };

/// The view's metrics as the engine reports them, without any
/// [MediaQuery] the app puts above [context].
MediaQueryData _engineMetrics(BuildContext context) =>
    MediaQueryData.fromView(View.of(context));

/// How many fingers at once show or hide the overlay.
const int kDuoProbeToggleFingers = 3;

/// Records the probe's log and shows its overlay above [child] (the app's
/// navigator). Only built while the probe is on ([duoProbeEnabled]).
class DuoProbeHost extends StatefulWidget {
  const DuoProbeHost({
    super.key,
    this.service,
    this.log,
    this.visible,
    required this.child,
  });

  /// The Duo bridge whose reports and scene events are recorded.
  final DuoGeometryService? service;

  /// Defaults to [DuoProbe.log] / [DuoProbe.visible]; tests pass their own.
  final DuoProbeLog? log;
  final ValueNotifier<bool>? visible;

  final Widget child;

  @override
  State<DuoProbeHost> createState() => _DuoProbeHostState();
}

class _DuoProbeHostState extends State<DuoProbeHost>
    with WidgetsBindingObserver {
  DuoProbeLog get _log => widget.log ?? DuoProbe.log;
  ValueNotifier<bool> get _visible => widget.visible ?? DuoProbe.visible;

  StreamSubscription<DuoSceneEvent>? _sceneEvents;

  /// The pointers down right now, for the three-finger toggle.
  final Set<int> _pointers = <int>{};
  Map<String, String>? _lastState;
  Map<String, String>? _lastMetrics;
  MediaQueryData? _metrics;
  AppLifecycleState? _lifecycle;
  DateTime? _lifecycleAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
    _lifecycleAt = DateTime.now();
    _log.add(
        'probe',
        'started, lifecycle ${_lifecycle?.name ?? 'unknown'}, '
            'bridge ${widget.service == null ? 'absent' : 'present'}');
    _attach(widget.service);
  }

  @override
  void didUpdateWidget(DuoProbeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      _detach(oldWidget.service);
      _attach(widget.service);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detach(widget.service);
    super.dispose();
  }

  void _attach(DuoGeometryService? service) {
    _lastState = null;
    if (service == null) return;
    service.state.addListener(_onState);
    _sceneEvents = service.sceneEventStream.listen(_onScene);
    _onState();
  }

  void _detach(DuoGeometryService? service) {
    service?.state.removeListener(_onState);
    unawaited(_sceneEvents?.cancel());
    _sceneEvents = null;
  }

  void _onState() {
    final fields = _stateFields(widget.service?.state.value);
    _logChanges('duo', _lastState, fields);
    _lastState = fields;
  }

  void _onScene(DuoSceneEvent e) {
    final native = e.nativeTime;
    final lag = native == null
        ? ''
        : ', native ${_clock(native)} '
            '(+${e.receivedAt.difference(native).inMilliseconds} ms to Dart)';
    _log.add('scene', '${e.name}, state ${e.activationState ?? '?'}$lag',
        at: e.receivedAt);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = DateTime.now();
    final since = _lifecycleAt == null
        ? ''
        : ' (+${now.difference(_lifecycleAt!).inMilliseconds} ms)';
    _log.add(
        'lifecycle', '${_lifecycle?.name ?? 'unknown'} → ${state.name}$since');
    _lifecycle = state;
    _lifecycleAt = now;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final metrics = MediaQuery.of(context);
    _metrics = metrics;
    // MediaQuery.of above already rebuilds on every metrics change.
    final fields = _metricFields(metrics, _engineMetrics(context));
    _logChanges('metrics', _lastMetrics, fields);
    _lastMetrics = fields;
  }

  /// One record per changed field (all of them the first time).
  void _logChanges(
      String category, Map<String, String>? before, Map<String, String> now) {
    for (final MapEntry(:key, :value) in now.entries) {
      final old = before?[key];
      if (old == value) continue;
      _log.add(category, old == null ? '$key $value' : '$key $old → $value');
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length == kDuoProbeToggleFingers) {
      _visible.value = !_visible.value;
      _log.add('probe', 'overlay ${_visible.value ? 'shown' : 'hidden'}');
      // The gesture is the probe's: cancel every finger, so no button or
      // gesture of the app under them acts on it (no Approve by accident).
      for (final pointer in _pointers) {
        GestureBinding.instance.cancelPointer(pointer);
      }
      _pointers.clear();
      return;
    }
    _logInsetTap(event);
  }

  void _onPointerGone(PointerEvent event) => _pointers.remove(event.pointer);

  /// Logs a touch that lands in the safe-area insets (beside the vertical
  /// bar, under the status bar, on the home indicator).
  void _logInsetTap(PointerDownEvent event) {
    final metrics = _metrics;
    if (metrics == null) return;
    final safe = metrics.padding.deflateRect(Offset.zero & metrics.size);
    final p = event.position;
    if (safe.contains(p)) return;
    _log.add(
        'tap',
        'in insets at ${_n(p.dx)},${_n(p.dy)} '
            '(safe ${_rect(safe)})');
  }

  @override
  Widget build(BuildContext context) => Listener(
        // Above the overlay too, so three fingers on it hide it again.
        behavior: HitTestBehavior.translucent,
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerGone,
        onPointerCancel: _onPointerGone,
        child: ValueListenableBuilder<bool>(
          valueListenable: _visible,
          child: widget.child,
          builder: (context, visible, child) => Stack(
            fit: StackFit.passthrough,
            children: [
              child!,
              if (visible)
                Positioned.fill(
                  child: _DuoProbePanel(
                    log: _log,
                    service: widget.service,
                    onClose: () => _visible.value = false,
                  ),
                ),
            ],
          ),
        ),
      );
}

/// The overlay: an opaque card at the bottom of the safe area with the
/// current values and the log, newest first.
class _DuoProbePanel extends StatelessWidget {
  const _DuoProbePanel({
    required this.log,
    required this.service,
    required this.onClose,
  });

  final DuoProbeLog log;
  final DuoGeometryService? service;
  final VoidCallback onClose;

  /// A terminal font for the readout, whatever the style (diagnostics).
  static TextStyle _mono(AppTypography type) => TextStyle(
        fontFamily: 'Menlo',
        fontFamilyFallback: const ['Courier New', 'monospace'],
        fontSize: type.caption2,
        height: 1.3,
      );

  /// The current values, as lines.
  List<String> _snapshot(BuildContext context) {
    final metrics = MediaQuery.of(context);
    final layout = AdaptiveScope.maybeOf(context);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return [
      for (final MapEntry(:key, :value)
          in _metricFields(metrics, _engineMetrics(context)).entries)
        '$key: $value',
      'lifecycle: ${lifecycle?.name ?? 'unknown'}',
      if (layout != null)
        'layout: ${layout.tier.name}, seam '
            '${layout.seam == null ? 'none' : _rect(layout.seam!)}'
            '${layout.foldMeasured ? ' (measured)' : ''}, rail '
            '${layout.railEdge.name}'
            '${layout.rail == null ? '' : ' ${_rect(layout.rail!.column)} '
                'top ${layout.rail!.top.toStringAsFixed(1)}'
                '${layout.rail!.inSystemBar ? ' in bar' : ''}'}',
      for (final MapEntry(:key, :value)
          in _stateFields(service?.state.value).entries)
        '$key: $value',
    ];
  }

  Future<void> _copy(BuildContext context) async {
    final text = [
      '# Duo probe snapshot',
      ..._snapshot(context),
      '# Log',
      log.dump(),
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    log.add('probe', 'copied ${log.entries.length} records to the clipboard');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final size = MediaQuery.sizeOf(context);
    // Neutral, never the accent: blue is reserved for Approve and the
    // active tab.
    final buttonStyle = TextButton.styleFrom(foregroundColor: cs.onSurface);
    final tokens = AppTokens.of(context);
    final textStyle = _mono(tokens.text).copyWith(color: cs.onSurface);
    return SafeArea(
      minimum: const EdgeInsets.all(8),
      child: Align(
        alignment: AlignmentDirectional.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: kContentMaxWidth,
            maxHeight: size.height * 0.45,
          ),
          child: Semantics(
            identifier: 'duo_probe_panel',
            container: true,
            // Opaque content layer, not glass.
            child: Material(
              color: cs.surfaceContainerHighest,
              elevation: 6,
              borderRadius:
                  BorderRadius.all(Radius.circular(tokens.shapes.overlay)),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 8, 8),
                child: ListenableBuilder(
                  listenable: log,
                  builder: (context, _) {
                    final entries = log.entries.reversed.toList();
                    final snapshot = _snapshot(context);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          children: [
                            Text(
                              'Duo probe · ${entries.length}',
                              style: theme.textTheme.titleSmall,
                            ),
                            ControlId(
                              'btn_duo_probe_copy',
                              child: TextButton.icon(
                                style: buttonStyle,
                                onPressed: () => _copy(context),
                                icon: const Icon(Icons.copy, size: 18),
                                label: const Text('Copy'),
                              ),
                            ),
                            ControlId(
                              'btn_duo_probe_clear',
                              child: TextButton.icon(
                                style: buttonStyle,
                                onPressed: log.clear,
                                icon:
                                    const Icon(Icons.delete_outline, size: 18),
                                label: const Text('Clear'),
                              ),
                            ),
                            ControlId(
                              'btn_duo_probe_close',
                              child: TextButton.icon(
                                style: buttonStyle,
                                onPressed: onClose,
                                icon: const Icon(Icons.close, size: 18),
                                label: const Text('Close'),
                              ),
                            ),
                          ],
                        ),
                        Flexible(
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            itemCount: snapshot.length + 1 + entries.length,
                            itemBuilder: (context, i) {
                              if (i == snapshot.length) {
                                return Divider(
                                    height: 12, color: cs.outlineVariant);
                              }
                              final line = i < snapshot.length
                                  ? snapshot[i]
                                  : entries[i - snapshot.length - 1].format();
                              // Diagnostics are English: left to right in
                              // every locale.
                              return Text(
                                line,
                                style: textStyle,
                                textDirection: TextDirection.ltr,
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
