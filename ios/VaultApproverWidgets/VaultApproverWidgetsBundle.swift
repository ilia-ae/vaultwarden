import SwiftUI
import WidgetKit

/// The widget extension (plan DUO-59): the shared "sign-in requests" Live
/// Activity (DUO-60), the static launcher widgets (DUO-64) and, on iOS 18+,
/// the Control Center / Lock Screen control (DUO-63). Their look follows
/// docs/design/DESIGN.md §9.7 (boards B55 and B56).
///
/// Nothing here reads vault data, tokens or keys: the extension has no App
/// Group and no keychain access group shared with the app. The Live Activity
/// gets its two numbers from the app through ActivityKit; the widgets and the
/// control are static and only open `PendingLink.url`.
@main
struct VaultApproverWidgetsBundle: WidgetBundle {
  var body: some Widget {
    PendingRequestsLiveActivity()
    LauncherWidget()
    if #available(iOS 18.0, *) {
      PendingRequestsControl()
    }
  }
}
