import ActivityKit
import Foundation

/// The one shared Live Activity "N sign-in requests" (plan DUO-60).
///
/// Compiled into both the app (`LiveActivityChannel` starts, updates and
/// ends it) and the widget extension (which draws it), so the two always
/// agree on the encoding.
///
/// What it holds is deliberately tiny, because a Live Activity is shown on
/// trusted system surfaces the app does not control (Lock Screen, Dynamic
/// Island, StandBy, a paired Apple Watch, the Mac menu bar through iPhone
/// Mirroring): only how many requests wait and when the soonest one runs out.
/// Never the fingerprint phrase, an email, an IP address, a server host, a
/// device name or type, or a request id. Approve and Deny never appear
/// outside the app either; a tap only opens `PendingLink.url`.
///
/// The static attributes are empty: both values change while the activity
/// runs, so they live in `ContentState`. Keep it that way; the Swift unit
/// test `LiveActivityPayloadTests` and the Dart test
/// `test/services/live_activity_service_test.dart` check the field list.
@available(iOS 16.1, *)
struct AuthRequestActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    /// Pending requests that can still be answered (at least 1).
    var count: Int
    /// When the soonest of them leaves its window, on this device's clock.
    var nearestExpiresAt: Date
  }

  /// The window a request can be answered in. Matches
  /// `kAuthRequestActionableWindow` in `lib/utils/constants.dart` (checked by
  /// `test/services/live_activity_service_test.dart`). Only used to draw the
  /// countdown ring.
  static let actionableWindow: TimeInterval = 300
}

@available(iOS 16.1, *)
extension AuthRequestActivityAttributes.ContentState {
  /// The ring's interval: the soonest request's whole window, ending when it
  /// expires.
  var ringInterval: ClosedRange<Date> {
    nearestExpiresAt.addingTimeInterval(-AuthRequestActivityAttributes.actionableWindow)
      ... nearestExpiresAt
  }
}

/// The only URL that any surface outside the app opens (Live Activity,
/// widgets, Control Center control, App Shortcut): the pending list, with no
/// request id and no data (plan DUO-58). The app's own link handling decides
/// what it may do, and an entry from outside always asks for Touch ID again.
enum PendingLink {
  static let url = URL(string: "vaultapprover://pending")!
}
