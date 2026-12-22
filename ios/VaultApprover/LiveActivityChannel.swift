import ActivityKit
import Flutter
import UIKit

/// Native side of `lib/services/live_activity_service.dart` (plan DUO-61):
/// starts, updates and ends the one shared "N sign-in requests" Live Activity
/// (`AuthRequestActivityAttributes`, drawn by the VaultApproverWidgets
/// extension).
///
/// Registered on the engine's messenger like `PrivacyChannel`, and only on
/// iOS 16.1+ (ActivityKit). Below that Dart finds no handler
/// (`MissingPluginException`) and treats Live Activities as unsupported.
///
/// Method channel `com.vaultapprover.app/live_activity`:
/// - `isSupported` → true.
/// - `show {count, nearestExpiresAt}` → Bool: starts the activity or updates
///   the running one. `nearestExpiresAt` is in milliseconds since the epoch
///   (device clock) and also becomes the stale date. False when the user or
///   the system turned Live Activities off, when a start is refused (the
///   app is not in the foreground), or while the user's dismissal is
///   respected (see below).
/// - `end {reason}`: ends every activity of this type at once
///   (`.immediate`). `reason` is for Dart's tests and logs only.
///
/// Nothing but the two numbers ever reaches ActivityKit (see the attributes
/// type for the list of what must never be shown).
///
/// If the user swipes the activity away on the Lock Screen, it is not put
/// back for the same requests: it comes back only when more requests wait
/// than when it was dismissed, or after it was ended (list empty, sign-out,
/// lock).
///
/// ActivityKit calls are asynchronous; they run one after another in the
/// order Dart sent them, so an `end` can never be overtaken by an earlier
/// `show`.
@available(iOS 16.1, *)
@MainActor
final class LiveActivityChannel: NSObject {
  static let channelName = "com.vaultapprover.app/live_activity"

  typealias State = AuthRequestActivityAttributes.ContentState

  private let channel: FlutterMethodChannel
  /// The last queued ActivityKit operation.
  private var tail: Task<Void, Never>?
  /// The activity this channel started or adopted.
  private var currentID: String?
  /// The count it showed last.
  private var lastCount = 0
  /// The count at which the user dismissed it; nil when not dismissed.
  private var dismissedCount: Int?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: LiveActivityChannel.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      LiveActivityChannel.onMain {
        guard let self else {
          result(FlutterMethodNotImplemented)
          return
        }
        self.handle(call, result: result)
      }
    }
  }

  /// Flutter calls channel handlers on the main thread; this runs `body` on
  /// the main actor without trapping if that ever changes (as
  /// `PrivacyChannel.onMain`, which is private to AppDelegate.swift).
  nonisolated private static func onMain(_ body: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
      MainActor.assumeIsolated(body)
    } else {
      nonisolated(unsafe) let body = body
      DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }
  }

  /// The engine this channel belongs to is gone (see `PrivacyChannel.detach`).
  /// The activity itself stays: the next engine's Dart side decides.
  func detach() {
    channel.setMethodCallHandler(nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(true)
    case "show":
      guard let state = LiveActivityChannel.state(from: call.arguments) else {
        result(
          FlutterError(
            code: "bad_args", message: "count >= 1 and nearestExpiresAt are required",
            details: nil))
        return
      }
      enqueue { [weak self] in
        let shown = await self?.show(state) ?? false
        result(shown)
      }
    case "end":
      enqueue { [weak self] in
        await self?.endAll()
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Parses `show`'s arguments; nil when malformed.
  nonisolated static func state(from arguments: Any?) -> State? {
    guard let args = arguments as? [String: Any],
      let count = (args["count"] as? NSNumber)?.intValue, count >= 1,
      let millis = (args["nearestExpiresAt"] as? NSNumber)?.doubleValue, millis.isFinite
    else { return nil }
    return State(count: count, nearestExpiresAt: Date(timeIntervalSince1970: millis / 1000))
  }

  private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
    let previous = tail
    tail = Task { @MainActor in
      await previous?.value
      await operation()
    }
  }

  // MARK: ActivityKit

  private typealias Live = Activity<AuthRequestActivityAttributes>

  private static func isRunning(_ activity: Live) -> Bool {
    switch activity.activityState {
    case .ended, .dismissed: return false
    default: return true
    }
  }

  private func show(_ state: State) async -> Bool {
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      await endAll()
      return false
    }
    let running = Live.activities.filter(LiveActivityChannel.isRunning)
    // Ours is gone although nobody here ended it: the user dismissed it.
    if let id = currentID, !running.contains(where: { $0.id == id }) {
      dismissedCount = lastCount
      currentID = nil
    }
    if let dismissed = dismissedCount {
      guard state.count > dismissed else { return false }
      dismissedCount = nil
    }
    // One activity at most: adopt the first (e.g. left over from an earlier
    // run of the app) and end any others.
    if let activity = running.first {
      for extra in running.dropFirst() {
        await LiveActivityChannel.end(extra)
      }
      await LiveActivityChannel.update(activity, to: state)
      currentID = activity.id
      lastCount = state.count
      return true
    }
    guard let activity = LiveActivityChannel.request(state) else { return false }
    currentID = activity.id
    lastCount = state.count
    return true
  }

  private func endAll() async {
    currentID = nil
    dismissedCount = nil
    lastCount = 0
    for activity in Live.activities {
      await LiveActivityChannel.end(activity)
    }
  }

  private static func request(_ state: State) -> Live? {
    do {
      if #available(iOS 16.2, *) {
        return try Live.request(
          attributes: AuthRequestActivityAttributes(),
          content: ActivityContent(state: state, staleDate: state.nearestExpiresAt),
          pushType: nil)
      } else {
        return try Live.request(
          attributes: AuthRequestActivityAttributes(), contentState: state, pushType: nil)
      }
    } catch {
      // Not in the foreground, too many activities, or turned off.
      return nil
    }
  }

  private static func update(_ activity: Live, to state: State) async {
    if #available(iOS 16.2, *) {
      await activity.update(ActivityContent(state: state, staleDate: state.nearestExpiresAt))
    } else {
      await activity.update(using: state)
    }
  }

  private static func end(_ activity: Live) async {
    if #available(iOS 16.2, *) {
      await activity.end(nil, dismissalPolicy: .immediate)
    } else {
      await activity.end(using: nil, dismissalPolicy: .immediate)
    }
  }
}
