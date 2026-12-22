import AppIntents
import Foundation

#if !WIDGET_EXTENSION
  import UIKit
#endif

/// "Sign-in requests": opens Vault Approver on its requests (plan DUO-63).
///
/// Used by the App Shortcut (Siri, Spotlight; `VaultApproverShortcuts` in the
/// app) and the Control Center / Lock Screen control (`PendingRequestsControl`
/// in the widget extension). Compiled into both targets: the control needs
/// the type, and because the intent opens the app the system runs `perform`
/// in the app's process.
///
/// It never answers a request and carries no parameter. In the app it opens
/// `PendingLink.url`, the same URL the Live Activity and the widgets open, so
/// every way in from outside goes through the app's one link handler (plan
/// DUO-58), which asks for Touch ID or Face ID again before anything is shown.
@available(iOS 16.0, *)
struct OpenPendingIntent: AppIntent {
  static let title: LocalizedStringResource = "Sign-in requests"
  static let description = IntentDescription(
    "Opens the waiting sign-in requests in Vault Approver.")

  /// iOS 16 to 25: run in the app, brought to the foreground first.
  static var openAppWhenRun: Bool { true }

  /// iOS 26+: the same, as an immediate foreground launch.
  @available(iOS 26.0, *)
  static var supportedModes: IntentModes { .foreground(.immediate) }

  @MainActor
  func perform() async throws -> some IntentResult {
    #if !WIDGET_EXTENSION
      // Delivered to the scene's `openURLContexts` like a tap on the Live
      // Activity: the app's link handler takes it from there.
      _ = await UIApplication.shared.open(PendingLink.url)
    #endif
    return .result()
  }
}
