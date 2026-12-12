import SwiftUI
import WidgetKit

/// Shared look of the extension's surfaces. Same rules as the app (plan,
/// stage 7): opaque backgrounds, no blue (the accent belongs to the app's
/// active tab and its Approve button, and neither exists out here), only
/// leading/trailing alignment, system text styles so Dynamic Type applies,
/// and an accessibility label on every element.
enum WidgetStyle {
  /// The app's glyph: the shield of its icon. Neutral, never tinted.
  static let glyphName = "lock.shield"

  /// Opaque card colour (asset `ActivityBackground`: white in light mode,
  /// the app's dark card colour #1C1D26 in dark mode).
  static let background = Color("ActivityBackground")
}

/// The app glyph, labelled for VoiceOver.
struct AppGlyph: View {
  var body: some View {
    Image(systemName: WidgetStyle.glyphName)
      .accessibilityLabel(Text("Vault Approver"))
  }
}

/// Reads `isDynamicIslandLimitedInWidth` (iOS 27+: the reduced-width compact
/// and minimal presentations of the iPhone Duo); false on older systems.
struct DynamicIslandWidthReader<Content: View>: View {
  @ViewBuilder let content: (_ limited: Bool) -> Content

  var body: some View {
    if #available(iOS 27.0, *) {
      LimitedWidthReader(content: content)
    } else {
      content(false)
    }
  }
}

@available(iOS 27.0, *)
private struct LimitedWidthReader<Content: View>: View {
  @Environment(\.isDynamicIslandLimitedInWidth) private var limited
  let content: (Bool) -> Content

  var body: some View { content(limited) }
}

extension View {
  /// The widget's opaque background: `containerBackground` on iOS 17+
  /// (required there), a plain background below.
  @ViewBuilder
  func widgetCardBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { WidgetStyle.background }
    } else {
      background(WidgetStyle.background)
    }
  }
}
