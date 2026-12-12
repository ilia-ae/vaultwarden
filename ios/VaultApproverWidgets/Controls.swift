import AppIntents
import SwiftUI
import WidgetKit

/// "Login requests" in Control Center and on the Lock Screen (plan DUO-63,
/// iOS 18+). The iPhone Duo has no Action button, so this is the quickest
/// way in. It runs `OpenPendingIntent`, which opens the app on its pending
/// list through `PendingLink.url`; nothing is answered from here.
@available(iOS 18.0, *)
struct PendingRequestsControl: ControlWidget {
  static let kind = "com.vaultapprover.app.widgets.pending-control"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: OpenPendingIntent()) {
        Label {
          Text("Login requests")
        } icon: {
          Image(systemName: WidgetStyle.glyphName)
        }
      }
    }
    .displayName("Login requests")
    .description("Opens the pending login requests in Vault Approver.")
  }
}
