import Flutter
import UIKit
import XCTest

@testable import VaultApprover

class VaultApproverTests: XCTestCase {

  func testExample() {
    // If you add code to the VaultApprover application, consider adding tests here.
    // See https://developer.apple.com/documentation/xctest for more information about using XCTest.
  }

}

/// The app-switcher cover (plan RD-75a; `PrivacyCover` in SceneDelegate.swift):
/// the app's ground colour in the app's theme and the app mark where the
/// lock screen has it, never at the centre.
final class PrivacyCoverTests: XCTestCase {

  private func defaults(_ values: [String: String]) -> UserDefaults {
    let name = "PrivacyCoverTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    addTeardownBlock { defaults.removePersistentDomain(forName: name) }
    for (key, value) in values {
      defaults.set(value, forKey: key)
    }
    return defaults
  }

  private func rgb(_ color: UIColor, _ style: UIUserInterfaceStyle) -> [Int] {
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
      .getRed(&r, green: &g, blue: &b, alpha: &a)
    return [r, g, b, a].map { Int(($0 * 255).rounded()) }
  }

  // MARK: Theme

  func testThemeIsDarkUnlessTheUserChoseOtherwise() {
    XCTAssertEqual(PrivacyCover.interfaceStyle(themeMode: nil), .dark)
    XCTAssertEqual(PrivacyCover.interfaceStyle(themeMode: "dark"), .dark)
    XCTAssertEqual(PrivacyCover.interfaceStyle(themeMode: "light"), .light)
    XCTAssertEqual(PrivacyCover.interfaceStyle(themeMode: "system"), .unspecified)
    // An unknown value reads as the default, as in SettingsService.
    XCTAssertEqual(PrivacyCover.interfaceStyle(themeMode: "sepia"), .dark)
  }

  func testKeysAreTheOnesSharedPreferencesWrites() {
    XCTAssertEqual(PrivacyCover.themeModeKey, "flutter.settings.theme_mode")
    XCTAssertEqual(PrivacyCover.localeKey, "flutter.settings.locale")
  }

  func testGroundIsOpaqueBlackOrLightGround() {
    XCTAssertEqual(rgb(PrivacyCover.ground, .dark), [0x00, 0x00, 0x00, 0xFF])
    XCTAssertEqual(rgb(PrivacyCover.ground, .light), [0xF2, 0xF2, 0xF7, 0xFF])
  }

  func testMarkColoursAreTheSameInBothThemes() {
    for style in [UIUserInterfaceStyle.dark, .light] {
      XCTAssertEqual(rgb(PrivacyCover.markFill, style), [0x00, 0x00, 0x00, 0xFF])
      XCTAssertEqual(rgb(PrivacyCover.markEdge, style), [0x2C, 0x2C, 0x2E, 0xFF])
      XCTAssertEqual(rgb(PrivacyCover.markGlyph, style), [0x0A, 0x68, 0xF0, 0xFF])
    }
  }

  func testCoverFollowsTheStoredTheme() {
    let frame = CGRect(x: 0, y: 0, width: 402, height: 874)
    XCTAssertEqual(
      PrivacyCoverView(frame: frame, defaults: defaults([:])).overrideUserInterfaceStyle, .dark)
    XCTAssertEqual(
      PrivacyCoverView(
        frame: frame, defaults: defaults([PrivacyCover.themeModeKey: "light"])
      ).overrideUserInterfaceStyle, .light)
    XCTAssertEqual(
      PrivacyCoverView(
        frame: frame, defaults: defaults([PrivacyCover.themeModeKey: "system"])
      ).overrideUserInterfaceStyle, .unspecified)
  }

  func testCoverIsOpaqueAndHiddenFromVoiceOver() {
    let cover = PrivacyCoverView(
      frame: CGRect(x: 0, y: 0, width: 402, height: 874), defaults: defaults([:]))
    XCTAssertEqual(rgb(cover.backgroundColor!, .dark), [0x00, 0x00, 0x00, 0xFF])
    XCTAssertTrue(cover.isOpaque)
    XCTAssertFalse(cover.isAccessibilityElement)
    XCTAssertTrue(cover.accessibilityElementsHidden)
    // No blur, no text: the mark is all there is.
    XCTAssertEqual(cover.subviews.count, 1)
    XCTAssertTrue(cover.subviews[0] is AppMarkView)
    XCTAssertFalse(cover.subviews.contains { $0 is UIVisualEffectView || $0 is UILabel })
  }

  // MARK: Direction

  func testDirectionFollowsTheAppLanguageThenTheSystem() {
    XCTAssertTrue(PrivacyCover.isRightToLeft(localeTag: "ar", system: .leftToRight))
    XCTAssertTrue(PrivacyCover.isRightToLeft(localeTag: "ar-SA", system: .leftToRight))
    XCTAssertFalse(PrivacyCover.isRightToLeft(localeTag: "en", system: .rightToLeft))
    XCTAssertFalse(PrivacyCover.isRightToLeft(localeTag: "ru", system: .rightToLeft))
    XCTAssertFalse(PrivacyCover.isRightToLeft(localeTag: "zh-Hans", system: .rightToLeft))
    XCTAssertFalse(PrivacyCover.isRightToLeft(localeTag: "zh_Hans", system: .rightToLeft))
    // No Language setting: as the system runs the app.
    XCTAssertTrue(PrivacyCover.isRightToLeft(localeTag: nil, system: .rightToLeft))
    XCTAssertTrue(PrivacyCover.isRightToLeft(localeTag: "", system: .rightToLeft))
    XCTAssertFalse(PrivacyCover.isRightToLeft(localeTag: nil, system: .leftToRight))
  }

  // MARK: Where the mark sits (boards B08, B32, B47; unlock_shell.dart)

  private func frame(
    _ width: CGFloat, _ height: CGFloat,
    top: CGFloat = 0, left: CGFloat = 0, right: CGFloat = 0, rtl: Bool = false
  ) -> CGRect {
    PrivacyCover.markFrame(
      in: CGSize(width: width, height: height),
      safeArea: UIEdgeInsets(top: top, left: left, bottom: 0, right: right),
      rightToLeft: rtl)
  }

  func testMarkOnTheIPhone() {
    // B08: mark 56 at x 16, y 150–206 under the 54 pt status bar.
    XCTAssertEqual(frame(402, 874, top: 54), CGRect(x: 16, y: 150, width: 56, height: 56))
    XCTAssertEqual(
      frame(402, 874, top: 54, rtl: true), CGRect(x: 402 - 16 - 56, y: 150, width: 56, height: 56))
    // Landscape: clear of the sensor housing at the leading edge.
    XCTAssertEqual(
      frame(874, 402, left: 62, right: 62), CGRect(x: 78, y: 96, width: 56, height: 56))
  }

  func testMarkOnTheDuoCover() {
    // B32: mark 56 at x 16, y 96–152; the 91 pt strip is on the right.
    XCTAssertEqual(frame(466, 678, right: 91), CGRect(x: 16, y: 96, width: 56, height: 56))
    // Right to left the strip stays where the hardware is.
    XCTAssertEqual(
      frame(466, 678, right: 91, rtl: true),
      CGRect(x: 375 - 16 - 56, y: 96, width: 56, height: 56))
  }

  func testMarkOnTheSpread() {
    // B47: mark 56 at x 20, y 96–152, on the left page.
    XCTAssertEqual(frame(951, 669, right: 84), CGRect(x: 20, y: 96, width: 56, height: 56))
    let rtl = frame(951, 669, right: 84, rtl: true)
    XCTAssertEqual(rtl.maxX, 951 / 2 - 20)
    XCTAssertEqual(rtl.minY, 96)
  }

  func testMarkOnTheStand() {
    XCTAssertEqual(frame(669, 951, top: 40), CGRect(x: 24, y: 136, width: 56, height: 56))
    XCTAssertEqual(
      frame(669, 951, top: 40, rtl: true),
      CGRect(x: 669 - 20 - 56, y: 136, width: 56, height: 56))
  }

  func testMarkIsNeverOnTheFoldOrAtTheCentre() {
    let windows: [(CGFloat, CGFloat, UIEdgeInsets)] = [
      (402, 874, UIEdgeInsets(top: 54, left: 0, bottom: 34, right: 0)),
      (466, 678, UIEdgeInsets(top: 0, left: 0, bottom: 21, right: 91)),
      (951, 669, UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 84)),
      (669, 951, UIEdgeInsets(top: 40, left: 0, bottom: 20, right: 0)),
      (1366, 1024, UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0)),
    ]
    for (width, height, safeArea) in windows {
      for rtl in [false, true] {
        let mark = PrivacyCover.markFrame(
          in: CGSize(width: width, height: height), safeArea: safeArea, rightToLeft: rtl)
        let name = "\(Int(width))x\(Int(height)) rtl=\(rtl)"
        let centre = CGPoint(x: width / 2, y: height / 2)
        XCTAssertFalse(mark.contains(centre), name)
        // §2 R8: nothing within 20 pt of the fold, which runs through the
        // centre along the window's shorter axis.
        let fold =
          width > height
          ? CGRect(x: width / 2 - 20, y: 0, width: 40, height: height)
          : CGRect(x: 0, y: height / 2 - 20, width: width, height: 40)
        XCTAssertFalse(mark.intersects(fold), name)
        XCTAssertTrue(CGRect(x: 0, y: 0, width: width, height: height).contains(mark), name)
      }
    }
  }

  func testMarkViewDrawsTheShieldInItsBox() throws {
    let mark = AppMarkView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
    mark.layoutIfNeeded()
    XCTAssertEqual(mark.layer.cornerRadius, 56 * 0.225, accuracy: 0.001)
    XCTAssertEqual(mark.layer.cornerCurve, .continuous)
    XCTAssertEqual(mark.layer.borderWidth, 1)
    let glyph = try XCTUnwrap(mark.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
    let box = try XCTUnwrap(glyph.path).boundingBoxOfPath
    // The glyph is 0.56 of the side and centred; the shield spans x 5–19 and
    // y 3–21 of its 24-unit grid.
    let scale: CGFloat = 56 * 0.56 / 24
    let origin: CGFloat = (56 - 56 * 0.56) / 2
    XCTAssertEqual(box.minX, origin + 5 * scale, accuracy: 0.01)
    XCTAssertEqual(box.maxX, origin + 19 * scale, accuracy: 0.01)
    XCTAssertEqual(box.minY, origin + 3 * scale, accuracy: 0.01)
    XCTAssertEqual(box.maxY, origin + 21 * scale, accuracy: 0.01)
    XCTAssertEqual(glyph.lineWidth, 2 * scale, accuracy: 0.001)
    XCTAssertNil(glyph.fillColor)
    XCTAssertEqual(glyph.lineCap, .round)
    XCTAssertEqual(glyph.lineJoin, .round)
  }
}
