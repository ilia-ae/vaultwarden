import SwiftUI
import WidgetKit

/// Shared look of the extension's surfaces: the "Cover & Signal" design
/// (docs/design/DESIGN.md §9.7, boards B55 and B56).
///
/// Rules (§2 R10 and §1.1): nothing out here shows more than a count and a
/// time, nothing is blue (blue belongs to the app's selection and its Approve
/// button, and neither exists outside the app), backgrounds are opaque,
/// alignment is leading/trailing only, text uses system styles so Dynamic
/// Type applies, and every element has an accessibility label or is hidden.
enum WidgetStyle {
  /// `tray` (§3.9): the Requests glyph. The shield stays with the app mark
  /// and the "Seen before" signal (§11 Δ4).
  static let traySymbol = "tray"

  /// `hourglass` (§3.9): the `time` tile, "expired".
  static let hourglassSymbol = "hourglass"

  /// `page` as an asset (`ActivityBackground`: #1C1C1E dark, #FFFFFF light),
  /// for the two places the system asks for a colour by itself: the Live
  /// Activity's background tint and the widget's container background.
  static let page = Color("ActivityBackground")
}

// MARK: - Tokens

/// The colours of DESIGN.md §3.1 and §3.2 that the extension uses, as opaque
/// values per appearance. Read it with `@Environment(\.widgetPalette)`; the
/// Dynamic Island is black in both appearances and always takes `dark`.
struct WidgetPalette: Equatable {
  /// Primary text.
  let label: Color
  /// Secondary text, the countdown ring.
  let label2: Color
  /// Neutral button fill (the island's "Open").
  let control: Color
  /// Neutral signal tile: fill and glyph (§3.2 `neutral` / `time`).
  let tileFill: Color
  let tileGlyph: Color

  static let dark = WidgetPalette(
    label: .white,
    label2: Color(hex: 0x98989F),
    control: Color(hex: 0x2C2C2E),
    tileFill: Color(hex: 0x3A3A3C),
    tileGlyph: .white)

  static let light = WidgetPalette(
    label: .black,
    label2: Color(hex: 0x636366),
    control: Color(hex: 0xE5E5EA),
    tileFill: Color(hex: 0xE5E5EA),
    tileGlyph: Color(hex: 0x3A3A3C))

  /// Increase Contrast (§3.1, the IC columns).
  static let darkIncreased = WidgetPalette(
    label: .white,
    label2: Color(hex: 0xAEAEB2),
    control: Color(hex: 0x3A3A3C),
    tileFill: Color(hex: 0x3A3A3C),
    tileGlyph: .white)

  static let lightIncreased = WidgetPalette(
    label: .black,
    label2: Color(hex: 0x3A3A3C),
    control: Color(hex: 0xD1D1D6),
    tileFill: Color(hex: 0xE5E5EA),
    tileGlyph: Color(hex: 0x3A3A3C))

  static func resolve(_ scheme: ColorScheme, _ contrast: ColorSchemeContrast) -> WidgetPalette {
    switch (scheme, contrast) {
    case (.dark, .increased): return darkIncreased
    case (.dark, _): return dark
    case (_, .increased): return lightIncreased
    default: return light
    }
  }
}

extension Color {
  /// An opaque sRGB colour from 0xRRGGBB.
  fileprivate init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: 1)
  }
}

extension EnvironmentValues {
  /// The palette of the current appearance.
  var widgetPalette: WidgetPalette {
    WidgetPalette.resolve(colorScheme, colorSchemeContrast)
  }

  /// The Dynamic Island's palette: dark whatever the appearance.
  var islandPalette: WidgetPalette {
    WidgetPalette.resolve(.dark, colorSchemeContrast)
  }
}

// MARK: - Signal tile

/// A neutral signal tile (§3.2): a filled rounded square with its glyph at
/// half the tile's size. Out here only two exist: `tray` (requests wait) and
/// `time` (the hourglass: expired). Decorative; the text beside it says the
/// same.
struct GlyphTile: View {
  enum Kind {
    case tray
    case time

    var symbol: String {
      switch self {
      case .tray: return WidgetStyle.traySymbol
      case .time: return WidgetStyle.hourglassSymbol
      }
    }
  }

  let kind: Kind
  /// 28, 32, 36 or 48 (§3.2).
  var size: CGFloat = 36
  /// nil = the current appearance.
  var palette: WidgetPalette?

  @Environment(\.widgetPalette) private var ambient
  @Environment(\.widgetRenderingMode) private var renderingMode

  /// §3.2: 8 · 9 · 10 · 12 for 28 · 32 · 36 · 48.
  static func cornerRadius(for size: CGFloat) -> CGFloat {
    switch size {
    case ..<30: return 8
    case ..<34: return 9
    case ..<42: return 10
    default: return 12
    }
  }

  var body: some View {
    let colors = palette ?? ambient
    // A tinted or vibrant surface keeps only each view's opacity: an opaque
    // tile would swallow its glyph, so the fill becomes a faint wash there.
    let fullColor = renderingMode == .fullColor
    ZStack {
      RoundedRectangle(cornerRadius: GlyphTile.cornerRadius(for: size), style: .continuous)
        .fill(fullColor ? colors.tileFill : Color.primary.opacity(0.18))
      SymbolGlyph(name: kind.symbol, size: size * 0.5)
        .foregroundStyle(fullColor ? colors.tileGlyph : Color.primary)
        .widgetAccentable()
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// An SF Symbol drawn inside a square of `size` points, whatever the
/// symbol's own proportions (§3.9 sizes glyphs by their box).
struct SymbolGlyph: View {
  let name: String
  let size: CGFloat
  var weight: Font.Weight = .semibold

  var body: some View {
    Image(systemName: name)
      .resizable()
      .scaledToFit()
      .font(.body.weight(weight))
      .frame(width: size, height: size)
  }
}

// MARK: - Dynamic Island width

/// Reads `isDynamicIslandLimitedInWidth` (iOS 27+: the reduced-width compact
/// and minimal presentations in the iPhone Duo's strip); false on older
/// systems.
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

// MARK: - Backgrounds

extension View {
  /// The widget's opaque `page` background. iOS 17+ wants it as the
  /// container background and adds the content margins itself; below that
  /// the view pads itself and draws the colour.
  @ViewBuilder
  func widgetCardBackground() -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(for: .widget) { WidgetStyle.page }
    } else {
      padding(16).background(WidgetStyle.page)
    }
  }
}
