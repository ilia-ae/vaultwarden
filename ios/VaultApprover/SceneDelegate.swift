import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

    /// Tag used to find the privacy cover.
    private let privacyTag = 99_887_766

    // MARK: - Privacy screen

    /// Called when the scene is about to resign active state (e.g. app switcher,
    /// notification centre pull-down, transition to background).
    /// We add an opaque cover (`PrivacyCoverView`: the app's ground colour and
    /// its mark, no data) so the iOS snapshot does not capture sensitive content.
    override func sceneWillResignActive(_ scene: UIScene) {
        DuoChannel.current?.sceneEvent("willResignActive", scene: scene)
        super.sceneWillResignActive(scene)
        guard let windowScene = scene as? UIWindowScene,
              let window = windowScene.windows.first else { return }

        // Avoid adding a duplicate overlay
        if window.viewWithTag(privacyTag) != nil { return }

        let overlay = PrivacyCoverView(frame: window.bounds)
        overlay.tag = privacyTag
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(overlay)
    }

    /// Called when the scene becomes active again.  Remove the overlay.
    override func sceneDidBecomeActive(_ scene: UIScene) {
        DuoChannel.current?.sceneEvent("didBecomeActive", scene: scene)
        super.sceneDidBecomeActive(scene)
        guard let windowScene = scene as? UIWindowScene,
              let window = windowScene.windows.first else { return }
        window.viewWithTag(privacyTag)?.removeFromSuperview()
    }

    // MARK: - Duo channel

    // Every scene lifecycle callback goes to `DuoChannel` first (before
    // Flutter's own handling, so the native order is kept): it re-reads the
    // fold when the scene comes back, and the diagnostics probe (DUO_PROBE
    // debug build or TestFlight) logs these next to Flutter's
    // AppLifecycleState (plan DUO-04).

    override func sceneDidEnterBackground(_ scene: UIScene) {
        DuoChannel.current?.sceneEvent("didEnterBackground", scene: scene)
        super.sceneDidEnterBackground(scene)
    }

    override func sceneWillEnterForeground(_ scene: UIScene) {
        DuoChannel.current?.sceneEvent("willEnterForeground", scene: scene)
        super.sceneWillEnterForeground(scene)
    }

    // MARK: - Entries from outside (plan DUO-58)

    // URLs of the app's own scheme go to `LinkChannel` (before the scene
    // becomes active, so Dart locks before it sees `resumed`); every other
    // URL (Google sign-in's callback) goes to Flutter and its plugins
    // untouched. Flutter's deep linking is off (Info.plist), so no URL ever
    // becomes a route.

    override func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        for context in connectionOptions.urlContexts where LinkChannel.isAppLink(context.url) {
            LinkChannel.receive(context.url)
        }
        super.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        let ours = URLContexts.filter { LinkChannel.isAppLink($0.url) }
        for context in ours {
            LinkChannel.receive(context.url)
        }
        let others = URLContexts.subtracting(ours)
        if !others.isEmpty {
            super.scene(scene, openURLContexts: others)
        }
    }
}

// MARK: - Privacy cover

/// What the app-switcher cover is made of (plan RD-75a; DESIGN.md §3.1 and
/// §3.10): the app's ground colour and its mark, nothing else. Pure values
/// and geometry, so the unit tests can check them without a window.
enum PrivacyCover {
    /// `shared_preferences` keeps the app's settings in the standard user
    /// defaults under a `flutter.` prefix (`SettingsService` in
    /// lib/services/settings_service.dart).
    static let themeModeKey = "flutter.settings.theme_mode"
    static let localeKey = "flutter.settings.locale"

    /// `ground` (§3.1): #000000 dark, #F2F2F7 light; the same with Increase
    /// Contrast.
    static let ground = UIColor { traits in
        traits.userInterfaceStyle == .light
            ? UIColor(red: 0xF2 / 255.0, green: 0xF2 / 255.0, blue: 0xF7 / 255.0, alpha: 1)
            : .black
    }

    /// The app mark (§3.10): the same in both themes.
    static let markFill = UIColor.black
    static let markEdge = UIColor(red: 0x2C / 255.0, green: 0x2C / 255.0, blue: 0x2E / 255.0, alpha: 1)
    static let markGlyph = UIColor(red: 0x0A / 255.0, green: 0x68 / 255.0, blue: 0xF0 / 255.0, alpha: 1)

    /// The mark's side on the lock screen (boards B08, B32, B47).
    static let markSize: CGFloat = 56

    /// The appearance the cover is drawn in, from the app's own Theme setting
    /// (`dark`, `light` or `system`): Dark unless the user chose otherwise,
    /// as in `SettingsService.themeMode`. `.unspecified` follows the system.
    static func interfaceStyle(themeMode: String?) -> UIUserInterfaceStyle {
        switch themeMode {
        case "light": return .light
        case "system": return .unspecified
        default: return .dark
        }
    }

    /// Whether the app reads right to left: by its own Language setting (a
    /// language tag such as `ar`) when one is set, otherwise as the system
    /// runs the app.
    static func isRightToLeft(
        localeTag: String?, system: UIUserInterfaceLayoutDirection
    ) -> Bool {
        guard let tag = localeTag, !tag.isEmpty else { return system == .rightToLeft }
        let language = tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? tag
        return NSLocale.characterDirection(forLanguage: language.lowercased()) == .rightToLeft
    }

    /// Where the mark sits in a window of `size`: the top-leading corner of
    /// the lock screen (lib/widgets/unlock_shell.dart), so the cover and the
    /// lock screen that may follow it show the mark in one place. Never the
    /// centre: the Duo's fold runs through it (§2 R8).
    ///
    /// - iPhone and the Duo's cover: 16 pt from the leading edge, 96 pt below
    ///   the status bar (the cover has none: its system bar is the vertical
    ///   strip, 80 pt or wider, that the safe area already leaves out).
    /// - Spread (840 pt or wider): on the left page, 20 pt in, 96 pt down;
    ///   right to left it ends 20 pt before the fold.
    /// - Stand (600 to 840 pt wide): 24 pt in, 96 pt below the status bar.
    static func markFrame(
        in size: CGSize, safeArea: UIEdgeInsets, rightToLeft: Bool
    ) -> CGRect {
        let leading: CGFloat
        let trailing: CGFloat
        let top: CGFloat
        var trailingEdge = size.width - safeArea.right
        if size.width < 600 || size.height < 560 {
            let strip = max(safeArea.left, safeArea.right) >= 80
            leading = 16
            trailing = 16
            top = (strip ? 0 : safeArea.top) + 96
        } else if size.width >= 840 {
            leading = 20
            trailing = 20
            top = 96
            trailingEdge = size.width / 2
        } else {
            leading = 24
            trailing = 20
            top = safeArea.top + 96
        }
        let x = rightToLeft ? trailingEdge - trailing - markSize : safeArea.left + leading
        return CGRect(x: x, y: top, width: markSize, height: markSize)
    }
}

/// The cover that hides the app while it is not in front (app switcher,
/// Control Centre, a system prompt): opaque ground in the app's theme and
/// the app mark where the lock screen has it. It shows no text and no data,
/// takes no touches and is not read by VoiceOver.
final class PrivacyCoverView: UIView {
    private let mark = AppMarkView()
    private let rightToLeft: Bool

    init(frame: CGRect, defaults: UserDefaults = .standard) {
        rightToLeft = PrivacyCover.isRightToLeft(
            localeTag: defaults.string(forKey: PrivacyCover.localeKey),
            system: UIApplication.shared.userInterfaceLayoutDirection)
        super.init(frame: frame)
        // The ground colour is dynamic: with Theme = System it follows the
        // system (also when iOS takes the snapshot in the other appearance),
        // otherwise the override pins it.
        overrideUserInterfaceStyle = PrivacyCover.interfaceStyle(
            themeMode: defaults.string(forKey: PrivacyCover.themeModeKey))
        backgroundColor = PrivacyCover.ground
        isOpaque = true
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        addSubview(mark)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        mark.frame = PrivacyCover.markFrame(
            in: bounds.size, safeArea: safeAreaInsets, rightToLeft: rightToLeft)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }
}

/// The app mark (DESIGN.md §3.10), drawn like `AppMark` in
/// lib/ui/kit/faces.dart: a black squircle (radius 0.225 × side) with a 1 pt
/// edge and the `shield.check` glyph of §3.9 at 0.56 × side, stroke 2 in the
/// glyph's 24-unit grid, round caps and joins.
final class AppMarkView: UIView {
    private let glyph = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = PrivacyCover.markFill
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = PrivacyCover.markEdge.cgColor
        glyph.fillColor = nil
        glyph.strokeColor = PrivacyCover.markGlyph.cgColor
        glyph.lineCap = .round
        glyph.lineJoin = .round
        layer.addSublayer(glyph)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        layer.cornerRadius = side * 0.225
        let box = side * 0.56
        let scale = box / 24
        var toBox = CGAffineTransform(
            translationX: (bounds.width - box) / 2, y: (bounds.height - box) / 2
        ).scaledBy(x: scale, y: scale)
        glyph.frame = bounds
        glyph.path = AppMarkView.shieldCheck.copy(using: &toBox)
        glyph.lineWidth = 2 * scale
    }

    /// `shield.check` (§3.9) in its 24-unit grid:
    /// `M12 3l7 3v5.5c0 4.4-3 8-7 9.5-4-1.5-7-5.1-7-9.5V6z` and
    /// `M8.8 12.2l2.2 2.2 4.2-4.4`.
    static let shieldCheck: CGPath = {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 12, y: 3))
        path.addLine(to: CGPoint(x: 19, y: 6))
        path.addLine(to: CGPoint(x: 19, y: 11.5))
        path.addCurve(
            to: CGPoint(x: 12, y: 21),
            control1: CGPoint(x: 19, y: 15.9), control2: CGPoint(x: 16, y: 19.5))
        path.addCurve(
            to: CGPoint(x: 5, y: 11.5),
            control1: CGPoint(x: 8, y: 19.5), control2: CGPoint(x: 5, y: 15.9))
        path.addLine(to: CGPoint(x: 5, y: 6))
        path.closeSubpath()
        path.move(to: CGPoint(x: 8.8, y: 12.2))
        path.addLine(to: CGPoint(x: 11, y: 14.4))
        path.addLine(to: CGPoint(x: 15.2, y: 10))
        return path
    }()
}
