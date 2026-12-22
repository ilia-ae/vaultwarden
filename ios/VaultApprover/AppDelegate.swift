import Flutter
import LocalAuthentication
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  /// In-app privacy channel (see `PrivacyChannel`) of the current implicit
  /// engine. The engine's own channel handlers keep it alive; this reference
  /// is only here so it can be detached when a newer engine replaces it.
  private var privacyChannel: PrivacyChannel?
  /// iPhone Duo channel (see `DuoChannel`) of the current implicit engine,
  /// kept for the same reason.
  private var duoChannel: DuoChannel?
  /// Entries from outside the app (see `LinkChannel`), same reason.
  private var linkChannel: LinkChannel?
  /// Live Activity channel (see `LiveActivityChannel`, iOS 16.1+) of the
  /// current implicit engine, kept for the same reason. `AnyObject` because
  /// a stored property cannot be limited to an OS version.
  private var liveActivityChannel: AnyObject?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// Called once per implicit engine (the storyboard's FlutterViewController
  /// creates it when the scene connects). App-level channels must be set up
  /// here rather than in `didFinishLaunching`: with UIScene there is no root
  /// FlutterViewController yet at launch.
  ///
  /// The app has a single scene (`UIApplicationSupportsMultipleScenes` is
  /// false), so a new engine means the scene was disconnected and reconnected
  /// and the previous engine is gone. Its Dart side never sends `cancel`, so
  /// the old channel is detached here to stop its observers.
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    privacyChannel?.detach()
    privacyChannel = PrivacyChannel(messenger: messenger)
    duoChannel?.detach()
    duoChannel = DuoChannel(messenger: messenger)
    DuoChannel.current = duoChannel
    linkChannel?.detach()
    linkChannel = LinkChannel(messenger: messenger)
    LinkChannel.current = linkChannel
    if #available(iOS 16.1, *) {
      (liveActivityChannel as? LiveActivityChannel)?.detach()
      liveActivityChannel = LiveActivityChannel(messenger: messenger)
    }
  }
}

// MARK: - Link channel

/// Native side of `lib/services/link_service.dart` (plan DUO-58): entries
/// into the app from outside through its own URL scheme, `vaultapprover:`.
///
/// Flutter's deep linking is off (`FlutterDeepLinkingEnabled` = false in
/// Info.plist), so no URL becomes a Navigator route. `SceneDelegate` hands
/// every URL of the app's scheme to `receive(_:)` (cold start: the scene's
/// connection options; running or suspended: `scene(_:openURLContexts:)`),
/// always before `sceneDidBecomeActive`; other URLs (Google sign-in) go on
/// to the plugins as before. Dart parses the URL: only
/// `vaultapprover://pending` opens anything (Vault > Pending), and every
/// entry locks the app so that only a fresh Touch ID opens it. Nothing is
/// ever approved or denied from a link.
///
/// The scheme is deliberately NOT registered in `CFBundleURLTypes`: other
/// apps and web pages then cannot open it at all. The app's own widget and
/// Live Activity (`widgetURL`, DUO-60/64) still open the containing app
/// with their URL [I, to be confirmed on the device with DUO-65]; register
/// the scheme only if that turns out not to work.
///
/// Method channel `com.vaultapprover.app/link`:
/// - native -> Dart `entry {seq, url}`: Dart answers `true` once handled;
///   until then the entry stays here for `take`.
/// - Dart -> native `take` -> the entry not delivered yet (cold start: Dart
///   was not listening), or nil; it is then gone.
@MainActor
final class LinkChannel: NSObject {
  static let channelName = "com.vaultapprover.app/link"
  static let scheme = "vaultapprover"

  /// The current engine's channel, for `SceneDelegate`.
  static weak var current: LinkChannel?

  /// The newest entry Dart has not confirmed yet (only the newest matters:
  /// every entry locks, and the newest says what to open).
  private static var undelivered: [String: Any]?
  private static var seq = 0

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: LinkChannel.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      PrivacyChannel.onMain {
        guard self != nil, call.method == "take" else {
          result(FlutterMethodNotImplemented)
          return
        }
        result(LinkChannel.undelivered)
        LinkChannel.undelivered = nil
      }
    }
  }

  func detach() {
    channel.setMethodCallHandler(nil)
    if LinkChannel.current === self { LinkChannel.current = nil }
  }

  /// Whether `url` is one of the app's own (case-insensitive scheme).
  static func isAppLink(_ url: URL) -> Bool {
    url.scheme?.lowercased() == scheme
  }

  /// Records an entry from outside and tells Dart at once. The URL is
  /// capped: Dart accepts one exact short URL and nothing else.
  static func receive(_ url: URL) {
    seq += 1
    let entry: [String: Any] = ["seq": seq, "url": String(url.absoluteString.prefix(256))]
    undelivered = entry
    current?.push(entry)
  }

  private func push(_ entry: [String: Any]) {
    let sent = entry["seq"] as? Int
    channel.invokeMethod("entry", arguments: entry) { reply in
      // Not handled (no Dart listener yet): keep it for `take`.
      guard (reply as? Bool) == true else { return }
      PrivacyChannel.onMain {
        if let pending = LinkChannel.undelivered?["seq"] as? Int, pending == sent {
          LinkChannel.undelivered = nil
        }
      }
    }
  }
}

// MARK: - Privacy channel

/// Native side of `lib/services/privacy_service.dart`.
///
/// Registered directly on the engine's messenger, not as a plugin, so it
/// needs no GeneratedPluginRegistrant sync.
///
/// Method channel `com.vaultapprover.app/privacy`:
/// - `copySensitive {text, ttlSeconds}`: writes to the general pasteboard with
///   `localOnly` (no Universal Clipboard) and a system `expirationDate`.
/// - `clearClipboardIfOurs` → Bool: empties the pasteboard if nothing was
///   copied since our last `copySensitive`, judged by `changeCount`. Reading
///   the contents would show the iOS paste prompt, so we never do.
/// - `clearClipboard` → Bool: empties the pasteboard unconditionally.
/// - `setSecureScreen {enabled}` → false: iOS cannot block screenshots.
/// - `setKeepAwake {enabled}` → true: `isIdleTimerDisabled` (Desk keep-awake;
///   the shell turns it off on lock, background and leaving Desk).
/// - `biometryType` → "faceID" / "touchID" / "none": the hardware
///   (`LAContext.biometryType`), also when nothing is enrolled, so the app
///   names the right method on a fresh device.
/// - `isScreenCaptured` → Bool: recording, AirPlay or mirroring is active.
/// - `isScreenshotsAllowedBuild` → false: an Android-only build flag
///   (`-Pallow-screenshots=true`); iOS has no such build.
/// - `systemShowsCopyConfirmation` → false: iOS shows nothing when the app
///   writes to the pasteboard, so the app keeps its own "Copied" message.
///
/// Event channel `com.vaultapprover.app/privacy/captured`: the capture state as
/// a Bool (the current state first, then changes) and the string `"screenshot"`
/// after the user takes a screenshot.
///
/// Main-actor isolated like the UIKit it drives. Flutter invokes channel
/// handlers on the main thread and every observer here uses the main queue;
/// `onMain` bridges those nonisolated callbacks without trapping if that ever
/// changes.
@MainActor
final class PrivacyChannel: NSObject, FlutterStreamHandler {
  static let methodChannelName = "com.vaultapprover.app/privacy"
  static let eventChannelName = "com.vaultapprover.app/privacy/captured"

  /// `UIPasteboard.general.changeCount` right after our last sensitive copy.
  /// Process-wide, like the pasteboard itself.
  private static var ownChangeCount: Int?

  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel

  private var eventSink: FlutterEventSink?
  private var observers: [NSObjectProtocol] = []
  /// `UITraitChangeRegistration` for `sceneCaptureState` (iOS 17+).
  private var traitRegistration: AnyObject?
  private weak var traitScene: UIWindowScene?
  /// Last capture state sent, so repeated signals are not re-sent.
  private var lastCaptured: Bool?

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: PrivacyChannel.methodChannelName, binaryMessenger: messenger)
    eventChannel = FlutterEventChannel(
      name: PrivacyChannel.eventChannelName, binaryMessenger: messenger)
    super.init()
    methodChannel.setMethodCallHandler { [weak self] call, result in
      PrivacyChannel.onMain {
        guard let self else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.handle(call, result: result)
      }
    }
    eventChannel.setStreamHandler(self)
  }

  /// Runs `body` on the main actor: inline on the main thread (the normal
  /// case), otherwise hops there instead of trapping in `assumeIsolated`.
  nonisolated fileprivate static func onMain(_ body: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
      MainActor.assumeIsolated(body)
    } else {
      // Handed to the main queue and never touched here again: a transfer,
      // not shared state. Swift 5 mode with strict concurrency needs this;
      // Swift 6 mode treats `@MainActor` closures as Sendable and flags it as
      // unnecessary, so drop it when migrating. Marking `body` @Sendable
      // instead adds warnings to every caller, even in the default build.
      nonisolated(unsafe) let body = body
      DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }
  }

  /// Stops observing because the engine this channel belongs to is gone,
  /// together with the Dart side that would have sent `cancel`.
  func detach() {
    stopObserving()
  }

  // MARK: Methods

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "copySensitive":
      guard let text = args?["text"] as? String else {
        result(FlutterError(code: "bad_args", message: "text is required", details: nil))
        return
      }
      let ttl = (args?["ttlSeconds"] as? NSNumber)?.doubleValue ?? 60
      copySensitive(text, ttl: max(ttl, 1))
      result(true)
    case "clearClipboardIfOurs":
      result(clearClipboardIfOurs())
    case "clearClipboard":
      UIPasteboard.general.items = []
      PrivacyChannel.ownChangeCount = nil
      result(true)
    case "setSecureScreen":
      result(false)
    case "setKeepAwake":
      UIApplication.shared.isIdleTimerDisabled = (args?["enabled"] as? Bool) == true
      result(true)
    case "biometryType":
      result(PrivacyChannel.biometryType())
    case "isScreenCaptured":
      result(currentCaptured())
    case "isScreenshotsAllowedBuild":
      result(false)
    case "systemShowsCopyConfirmation":
      result(false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// `LAContext.biometryType` is set by `canEvaluatePolicy` whatever it
  /// returns, so it names the sensor even with no face or finger enrolled.
  private static func biometryType() -> String {
    let context = LAContext()
    var error: NSError?
    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    switch context.biometryType {
    case .faceID: return "faceID"
    case .touchID: return "touchID"
    default: return "none"
    }
  }

  private func copySensitive(_ text: String, ttl: TimeInterval) {
    let pasteboard = UIPasteboard.general
    // utf8PlainText is what `UIPasteboard.string` (and Flutter's
    // Clipboard.setData) writes, so every paste target reads it.
    pasteboard.setItems(
      [[UTType.utf8PlainText.identifier: text]],
      options: [
        .localOnly: true,
        .expirationDate: Date().addingTimeInterval(ttl),
      ])
    PrivacyChannel.ownChangeCount = pasteboard.changeCount
  }

  private func clearClipboardIfOurs() -> Bool {
    let pasteboard = UIPasteboard.general
    guard let own = PrivacyChannel.ownChangeCount else { return false }
    PrivacyChannel.ownChangeCount = nil
    // Anything copied since (or the expiry itself) bumps changeCount.
    guard pasteboard.changeCount == own else { return false }
    pasteboard.items = []
    return true
  }

  // MARK: Capture state

  /// The scene showing Flutter; the app has a single window scene.
  private func windowScene() -> UIWindowScene? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    return scenes.first { $0.activationState == .foregroundActive }
      ?? scenes.first { $0.activationState == .foregroundInactive }
      ?? scenes.first
  }

  /// True while the screen is recorded, mirrored or AirPlayed. On iOS 17+ the
  /// scene's `sceneCaptureState` trait is also consulted (Apple's successor to
  /// `UIScreen.isCaptured`); either one reporting capture wins.
  private func currentCaptured() -> Bool {
    // No window scene means no Flutter UI on screen to capture.
    guard let scene = windowScene() else { return false }
    if #available(iOS 17.0, *), scene.traitCollection.sceneCaptureState == .active {
      return true
    }
    return scene.screen.isCaptured
  }

  private func emitCaptured(_ captured: Bool) {
    guard let sink = eventSink, captured != lastCaptured else { return }
    lastCaptured = captured
    sink(captured)
  }

  /// Re-reads the state; used by every trigger so they cannot disagree.
  private func refreshCaptured() {
    emitCaptured(currentCaptured())
  }

  private func observeSceneCaptureState() {
    guard #available(iOS 17.0, *), let scene = windowScene() else { return }
    if traitRegistration != nil, traitScene === scene { return }
    stopObservingSceneCaptureState()
    traitScene = scene
    traitRegistration = scene.registerForTraitChanges(
      [UITraitSceneCaptureState.self]
    ) { [weak self] (_: UIWindowScene, _: UITraitCollection) in
      self?.refreshCaptured()
    }
  }

  private func stopObservingSceneCaptureState() {
    if #available(iOS 17.0, *),
      let scene = traitScene,
      let registration = traitRegistration as? UITraitChangeRegistration
    {
      scene.unregisterForTraitChanges(registration)
    }
    traitRegistration = nil
    traitScene = nil
  }

  // MARK: FlutterStreamHandler

  nonisolated func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    PrivacyChannel.onMain { self.startObserving(events) }
    return nil
  }

  nonisolated func onCancel(withArguments arguments: Any?) -> FlutterError? {
    PrivacyChannel.onMain { self.stopObserving() }
    return nil
  }

  private func startObserving(_ events: @escaping FlutterEventSink) {
    stopObserving()
    eventSink = events
    let center = NotificationCenter.default
    observers = [
      center.addObserver(
        forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main
      ) { [weak self] _ in
        PrivacyChannel.onMain { self?.refreshCaptured() }
      },
      center.addObserver(
        forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main
      ) { [weak self] _ in
        PrivacyChannel.onMain { self?.eventSink?("screenshot") }
      },
      // Capture may have started or stopped while inactive (e.g. from Control
      // Centre), and the scene object may be new: re-check and re-attach.
      center.addObserver(
        forName: UIScene.didActivateNotification, object: nil, queue: .main
      ) { [weak self] _ in
        PrivacyChannel.onMain {
          self?.observeSceneCaptureState()
          self?.refreshCaptured()
        }
      },
    ]
    observeSceneCaptureState()
    refreshCaptured()
  }

  private func stopObserving() {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
    stopObservingSceneCaptureState()
    eventSink = nil
    lastCaptured = nil
  }
}

// MARK: - Duo channel

/// Native side of `lib/services/duo_geometry.dart` (plan DUO-29): what UIKit
/// knows about the iPhone Duo's fold, hinge and vertical bar, which Flutter
/// does not report on iOS yet (flutter#192515). No plugin: registered on the
/// engine's messenger like `PrivacyChannel`.
///
/// Method channel `com.vaultapprover.app/duo`:
/// - `start {sceneEvents}` → the current report, or nil below iOS 27.1
///   (the Duo APIs exist from 27.1 on). Then pushes `state` with a new report
///   whenever it changes, and with `sceneEvents` every scene lifecycle
///   callback `SceneDelegate` forwards as `scene {event, time, state}`.
/// - `sceneEvents {enabled}`: forward scene callbacks or not (the
///   diagnostics probe was turned on or off while started).
/// - `stop`: no more pushes.
/// - `state` → the current report (or nil).
/// - `isTestFlight` → whether this is a TestFlight install (a sandbox App
///   Store receipt), on every iOS version the app runs on, not only 27.1+.
///   Dart turns the diagnostics probe on in a release build that says yes;
///   an App Store install never does.
///
/// A report (iOS 27.1+): `seq` (counter), `hinge` (`UIHinge.Status`:
/// unknown / closed / partiallyOpen / fullyOpen, or `none` without a hinge;
/// never the angle, Apple advises status over angle), `division` and
/// `occlusion` (`UIView.reservedRegions(kind:options: .includeInactive)` of
/// the Flutter view: x, y, width, height, active, margins [t, l, b, r]),
/// `verticalBarEdge` (unspecified / leading / trailing), `layoutDirection`
/// (ltr / rtl, what the edge is relative to), `reduceTransparency`,
/// `window` [w, h], `screen` {width, height, scale, nativeWidth,
/// nativeHeight, id}, `sizeClass` [h, v], `orientation`.
///
/// UIKit posts no notification when reserved regions change, so the report
/// is re-read on every hinge update (`UIHingeInteraction`), every trait
/// change that affects the vertical bar, layout direction or size classes,
/// every layout of the Flutter view (bounds), on activation and on a Reduce
/// Transparency change, and sent only when it differs from the last one.
@MainActor
final class DuoChannel: NSObject {
  static let channelName = "com.vaultapprover.app/duo"

  /// The current engine's channel, for `SceneDelegate`'s lifecycle events.
  static weak var current: DuoChannel?

  private let channel: FlutterMethodChannel
  /// Dart called `start` and not `stop`.
  private var started = false
  private var forwardSceneEvents = false
  private var observers: [NSObjectProtocol] = []
  /// A `DuoTrackerView` (iOS 27.1+) inside the Flutter view.
  private var tracker: UIView?
  /// The last report sent (without `seq`).
  private var lastReport: NSDictionary?
  private var seq = 0
  private var refreshScheduled = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: DuoChannel.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      PrivacyChannel.onMain {
        guard let self else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.handle(call, result: result)
      }
    }
  }

  /// The engine this channel belongs to is gone (see `PrivacyChannel.detach`).
  func detach() {
    stop()
    if DuoChannel.current === self { DuoChannel.current = nil }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "start":
      let args = call.arguments as? [String: Any]
      forwardSceneEvents = (args?["sceneEvents"] as? Bool) ?? false
      started = true
      startObserving()
      result(stampedReport(force: true))
    case "stop":
      stop()
      result(nil)
    case "state":
      result(stampedReport(force: true))
    case "sceneEvents":
      let args = call.arguments as? [String: Any]
      forwardSceneEvents = started && ((args?["enabled"] as? Bool) ?? false)
      result(nil)
    case "isTestFlight":
      result(DuoChannel.isTestFlightInstall)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Install source

  /// A TestFlight install: its App Store receipt is the sandbox one. An App
  /// Store install's is `receipt`, so it is never taken for TestFlight. (A
  /// build installed from Xcode also has a sandbox receipt; Dart asks only
  /// in a release build.)
  static var isTestFlightInstall: Bool {
    (Bundle.main as AppStoreReceiptLocating).appStoreReceiptURL?.lastPathComponent
      == "sandboxReceipt"
  }

  // MARK: Scene events (from SceneDelegate)

  /// A scene lifecycle callback: re-reads the geometry when the scene comes
  /// back, and forwards the event while Dart's diagnostics probe is on
  /// (`start {sceneEvents}`, then `sceneEvents {enabled}`).
  func sceneEvent(_ name: String, scene: UIScene) {
    guard started else { return }
    if name == "didBecomeActive" || name == "willEnterForeground" {
      attachTracker()
      scheduleRefresh()
    }
    guard forwardSceneEvents else { return }
    channel.invokeMethod(
      "scene",
      arguments: [
        "event": name,
        "time": Date().timeIntervalSince1970 * 1000,
        "state": DuoChannel.activationStateName(scene.activationState),
      ])
  }

  private static func activationStateName(_ state: UIScene.ActivationState) -> String {
    switch state {
    case .unattached: return "unattached"
    case .foregroundActive: return "foregroundActive"
    case .foregroundInactive: return "foregroundInactive"
    case .background: return "background"
    @unknown default: return "unknown"
    }
  }

  // MARK: Observing

  private func startObserving() {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = [
      NotificationCenter.default.addObserver(
        forName: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
        object: nil, queue: .main
      ) { [weak self] _ in
        PrivacyChannel.onMain { self?.scheduleRefresh() }
      }
    ]
    attachTracker()
  }

  private func stop() {
    started = false
    attachRetries = 0
    forwardSceneEvents = false
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
    tracker?.removeFromSuperview()
    tracker = nil
    lastReport = nil
  }

  /// The Flutter view: the root view of the app's single window scene.
  private func hostView() -> UIView? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene =
      scenes.first { $0.activationState == .foregroundActive }
      ?? scenes.first { $0.activationState == .foregroundInactive }
      ?? scenes.first
    let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
    return window?.rootViewController?.view
  }

  /// Retries left for `attachTracker` while the scene has no Flutter view.
  private var attachRetries = 0

  /// Puts the tracker into the current Flutter view (once per view). If
  /// Dart starts before the scene has its window, tries again a few times
  /// (the next activation would attach it anyway).
  private func attachTracker() {
    guard #available(iOS 27.1, *), started else { return }
    guard let host = hostView() else {
      guard attachRetries < 10 else { return }
      attachRetries += 1
      Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: 200_000_000)
        self?.attachTracker()
      }
      return
    }
    attachRetries = 0
    if let tracker, tracker.superview === host { return }
    tracker?.removeFromSuperview()
    let view = DuoTrackerView(frame: host.bounds) { [weak self] in
      self?.scheduleRefresh()
    }
    host.insertSubview(view, at: 0)
    tracker = view
  }

  /// Coalesces the triggers of one run-loop turn into one re-read.
  private func scheduleRefresh() {
    guard started, !refreshScheduled else { return }
    refreshScheduled = true
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.refreshScheduled = false
      if let report = self.stampedReport(force: false) {
        self.channel.invokeMethod("state", arguments: report)
      }
    }
  }

  /// The current report with a new `seq`, or nil: below iOS 27.1, before
  /// `start`, or (unless [force]) when nothing changed since the last one.
  private func stampedReport(force: Bool) -> [String: Any]? {
    guard #available(iOS 27.1, *), started else { return nil }
    let report = DuoChannel.report(
      host: (tracker?.superview) ?? hostView(),
      tracker: tracker as? DuoTrackerView)
    let body = NSDictionary(dictionary: report)
    if !force, let lastReport, lastReport.isEqual(body) { return nil }
    lastReport = body
    seq += 1
    var stamped = report
    stamped["seq"] = seq
    return stamped
  }

  // MARK: Report

  @available(iOS 27.1, *)
  private static func report(host: UIView?, tracker: DuoTrackerView?) -> [String: Any] {
    var out: [String: Any] = [
      "hinge": hingeName(tracker?.hingeStatus),
      "reduceTransparency": UIAccessibility.isReduceTransparencyEnabled,
    ]
    guard let host else { return out }
    let traits = host.traitCollection
    out["verticalBarEdge"] = edgeName(traits.verticalBarEdge)
    out["layoutDirection"] = traits.layoutDirection == .rightToLeft ? "rtl" : "ltr"
    out["sizeClass"] = [
      sizeClassName(traits.horizontalSizeClass), sizeClassName(traits.verticalSizeClass),
    ]
    out["window"] = [Double(host.bounds.width), Double(host.bounds.height)]
    out["division"] = host.reservedRegions(kind: .division, options: .includeInactive)
      .map(encode)
    out["occlusion"] = host.reservedRegions(kind: .occlusion, options: .includeInactive)
      .map(encode)
    if let scene = host.window?.windowScene {
      let screen = scene.screen
      out["screen"] = [
        "width": Double(screen.bounds.width),
        "height": Double(screen.bounds.height),
        "scale": Double(screen.scale),
        "nativeWidth": Double(screen.nativeBounds.width),
        "nativeHeight": Double(screen.nativeBounds.height),
        "id": String(describing: Unmanaged.passUnretained(screen).toOpaque()),
      ]
      out["orientation"] = orientationName(scene.effectiveGeometry.interfaceOrientation)
    }
    return out
  }

  @available(iOS 27.1, *)
  private static func encode(_ region: UIView.ReservedRegion) -> [String: Any] {
    let f = region.frame
    let m = region.margins
    return [
      "x": Double(f.origin.x),
      "y": Double(f.origin.y),
      "width": Double(f.size.width),
      "height": Double(f.size.height),
      "active": region.isActive,
      "margins": [Double(m.top), Double(m.left), Double(m.bottom), Double(m.right)],
    ]
  }

  /// `nil` = the hierarchy provides no hinge (or no update yet).
  @available(iOS 27.1, *)
  private static func hingeName(_ status: UIHinge.Status?) -> String {
    guard let status else { return "none" }
    switch status {
    case .unknown: return "unknown"
    case .closed: return "closed"
    case .partiallyOpen: return "partiallyOpen"
    case .fullyOpen: return "fullyOpen"
    @unknown default: return "unknown"
    }
  }

  @available(iOS 27.1, *)
  private static func edgeName(_ edge: UIVerticalBarEdge) -> String {
    switch edge {
    case .unspecified: return "unspecified"
    case .leading: return "leading"
    case .trailing: return "trailing"
    @unknown default: return "unspecified"
    }
  }

  private static func sizeClassName(_ sizeClass: UIUserInterfaceSizeClass) -> String {
    switch sizeClass {
    case .compact: return "compact"
    case .regular: return "regular"
    case .unspecified: return "unspecified"
    @unknown default: return "unspecified"
    }
  }

  private static func orientationName(_ orientation: UIInterfaceOrientation) -> String {
    switch orientation {
    case .portrait: return "portrait"
    case .portraitUpsideDown: return "portraitUpsideDown"
    case .landscapeLeft: return "landscapeLeft"
    case .landscapeRight: return "landscapeRight"
    case .unknown: return "unknown"
    @unknown default: return "unknown"
    }
  }
}

/// `Bundle.appStoreReceiptURL`, deprecated since iOS 18 in favour of
/// StoreKit 2's `AppTransaction` (async, and it may ask the App Store). The
/// receipt's location is still the simplest synchronous answer to "is this
/// TestFlight" on every iOS the app supports (15+), and it is only read,
/// never validated. Read through this protocol, so the one deliberate use
/// of the deprecated property stays warning-free also once the deployment
/// target reaches iOS 18 (a direct read warns from there on).
private protocol AppStoreReceiptLocating {
  var appStoreReceiptURL: URL? { get }
}

extension Bundle: AppStoreReceiptLocating {}

/// An invisible, untouchable view that fills the Flutter view and tells
/// `DuoChannel` when anything its report depends on may have changed: the
/// hinge (`UIHingeInteraction` lives on a view), the traits behind
/// `verticalBarEdge`, the layout direction and size classes, the bounds
/// (every layout) and the safe area (the vertical bar's inset). It draws
/// nothing and is hidden from accessibility.
@available(iOS 27.1, *)
private final class DuoTrackerView: UIView {
  private let onChange: @MainActor () -> Void
  /// The hinge's last status; nil until the first update or while the
  /// hierarchy provides no hinge.
  private(set) var hingeStatus: UIHinge.Status?

  init(frame: CGRect, onChange: @escaping @MainActor () -> Void) {
    self.onChange = onChange
    super.init(frame: frame)
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    accessibilityElementsHidden = true
    backgroundColor = .clear
    autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addInteraction(
      UIHingeInteraction { [weak self] _, update in
        let status = update.hinge?.status
        PrivacyChannel.onMain {
          guard let self else { return }
          self.hingeStatus = status
          self.onChange()
        }
      })
    let traits: [UITrait] =
      UITraitCollection.systemTraitsAffectingVerticalBarEdge + [
        UITraitLayoutDirection.self, UITraitHorizontalSizeClass.self,
        UITraitVerticalSizeClass.self,
      ]
    registerForTraitChanges(traits) { (view: DuoTrackerView, _: UITraitCollection) in
      view.onChange()
    }
  }

  required init?(coder: NSCoder) {
    return nil
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    onChange()
  }

  /// The vertical bar widens and the Dynamic Island lengthens with a Live
  /// Activity (plan DUO-68): re-read the camera regions with the new insets.
  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    onChange()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    onChange()
  }
}
