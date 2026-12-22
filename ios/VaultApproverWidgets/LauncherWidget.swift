import SwiftUI
import WidgetKit

/// Static launcher widgets (plan DUO-64, restyled per DESIGN.md §9.7 board
/// B56): `systemSmall` for the Home Screen and Today View, and
/// `accessoryCircular` for the Lock Screen. They hold no data at all (the
/// app never hands vault data or tokens to the extension), so they show no
/// count, never refresh, and a tap opens `PendingLink.url`.
struct LauncherWidget: Widget {
  static let kind = "com.vaultapprover.app.widgets.launcher"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: LauncherProvider()) { _ in
      LauncherWidgetView()
    }
    .configurationDisplayName(Text("Sign-in requests"))
    .description(Text("Opens the waiting sign-in requests in Vault Approver."))
    .supportedFamilies([.accessoryCircular, .systemSmall])
  }
}

/// One entry, forever: there is nothing to update.
struct LauncherProvider: TimelineProvider {
  struct Entry: TimelineEntry {
    let date: Date
  }

  func placeholder(in context: Context) -> Entry { Entry(date: Date()) }

  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(Entry(date: Date()))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    completion(Timeline(entries: [Entry(date: Date())], policy: .never))
  }
}

struct LauncherWidgetView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    content
      .widgetURL(PendingLink.url)
  }

  @ViewBuilder
  private var content: some View {
    switch family {
    case .accessoryCircular:
      AccessoryLauncher()
    default:
      SmallLauncher()
    }
  }
}

/// Lock Screen: the `tray` on the system's accessory backdrop. Monochrome
/// by nature, so Always-On dims it without artefacts.
private struct AccessoryLauncher: View {
  var body: some View {
    GeometryReader { proxy in
      ZStack {
        AccessoryWidgetBackground()
        // 28 in a 72 pt circle (B56).
        SymbolGlyph(
          name: WidgetStyle.traySymbol,
          size: min(proxy.size.width, proxy.size.height) * 28 / 72)
          .widgetAccentable()
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text("Sign-in requests"))
    .accessoryWidgetContainerBackground()
  }
}

/// Home Screen / Today View: the `tray` tile at the top, then "Sign-in
/// requests" over "Open to check" on opaque `page`. No count: the widget
/// knows nothing.
private struct SmallLauncher: View {
  @Environment(\.widgetPalette) private var palette
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    // On a tinted or clear Home Screen the system keeps only opacity; its
    // own primary and secondary styles read better there than fixed greys.
    let fullColor = renderingMode == .fullColor
    VStack(alignment: .leading, spacing: 0) {
      GlyphTile(kind: .tray, size: 28)
      Spacer(minLength: 8)
      Text("Sign-in requests")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(fullColor ? palette.label : Color.primary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)
      Text("Open to check")
        .font(.footnote)
        .foregroundStyle(fullColor ? palette.label2 : Color.secondary)
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    // The text block ends 24 pt above the edge (16 of margin and these 8).
    .padding(.bottom, 8)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityElement(children: .combine)
    .widgetCardBackground()
  }
}

extension View {
  /// Accessory widgets need a container background on iOS 17+ too; the
  /// system removes it on the Lock Screen.
  @ViewBuilder
  fileprivate func accessoryWidgetContainerBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { Color.clear }
    } else {
      self
    }
  }
}

#if DEBUG
  struct LauncherWidget_Previews: PreviewProvider {
    static var previews: some View {
      Group {
        LauncherWidgetView()
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small")
        LauncherWidgetView()
          .environment(\.colorScheme, .light)
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small, light")
        LauncherWidgetView()
          .environment(\.locale, Locale(identifier: "ru"))
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small, ru")
        LauncherWidgetView()
          .environment(\.locale, Locale(identifier: "ar"))
          .environment(\.layoutDirection, .rightToLeft)
          .previewContext(WidgetPreviewContext(family: .systemSmall))
          .previewDisplayName("Small, ar (RTL)")
        LauncherWidgetView()
          .previewContext(WidgetPreviewContext(family: .accessoryCircular))
          .previewDisplayName("Lock Screen circular")
      }
    }
  }
#endif
