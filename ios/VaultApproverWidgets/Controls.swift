import AppIntents
import LocalAuthentication
import SwiftUI
import WidgetKit

/// "Sign-in requests" in Control Center and on the Lock Screen (plan DUO-63,
/// iOS 18+; DESIGN.md §9.7 board B56). The iPhone Duo has no Action button,
/// so this is the quickest way in. It runs `OpenPendingIntent`, which opens
/// the app on its requests through `PendingLink.url`; nothing is answered
/// from here, and the control shows no count.
///
/// The round control is the `tray` alone; the wide one adds the title and
/// what a tap leads to: "Opens behind Touch ID".
@available(iOS 18.0, *)
struct PendingRequestsControl: ControlWidget {
  static let kind = "com.vaultapprover.app.widgets.pending-control"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton("Sign-in requests", action: OpenPendingIntent()) { _ in
        Label {
          UnlockMethod.current.opensBehind
        } icon: {
          Image(systemName: WidgetStyle.traySymbol)
        }
      }
    }
    .displayName("Sign-in requests")
    .description("Opens the waiting sign-in requests in Vault Approver.")
  }
}

/// What unlocks the app on this device, for the control's second line.
///
/// Read from the hardware, so the iPhone Duo says "Touch ID" and never
/// "Face ID" (§2 R12) and a Face ID iPhone says "Face ID". Only the kind of
/// sensor is asked for: nothing is evaluated, and no prompt appears. When
/// the system does not tell (no biometry set up, or a kind this build does
/// not know), the wording names neither.
enum UnlockMethod {
  case touchID
  case faceID
  case unknown

  static var current: UnlockMethod {
    let context = LAContext()
    // `biometryType` is only set once the policy was checked; the answer
    // itself (enrolled or not) does not matter here.
    _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    switch context.biometryType {
    case .touchID: return .touchID
    case .faceID: return .faceID
    default: return .unknown
    }
  }

  /// "Opens behind Touch ID" / "Opens behind Face ID" / "Opens behind the
  /// app lock". The product names stay as Apple writes them.
  var opensBehind: Text {
    switch self {
    case .touchID: return Text("Opens behind \("Touch ID")")
    case .faceID: return Text("Opens behind \("Face ID")")
    case .unknown: return Text("Opens behind the app lock")
    }
  }
}
