import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {

    /// Tag used to find the privacy overlay view.
    private let privacyTag = 99_887_766

    // MARK: - Privacy screen

    /// Called when the scene is about to resign active state (e.g. app switcher,
    /// notification centre pull-down, transition to background).
    /// We add an opaque overlay so the iOS snapshot does not capture sensitive content.
    override func sceneWillResignActive(_ scene: UIScene) {
        DuoChannel.current?.sceneEvent("willResignActive", scene: scene)
        super.sceneWillResignActive(scene)
        guard let windowScene = scene as? UIWindowScene,
              let window = windowScene.windows.first else { return }

        // Avoid adding a duplicate overlay
        if window.viewWithTag(privacyTag) != nil { return }

        let blur = UIBlurEffect(style: .systemMaterial)
        let overlay = UIVisualEffectView(effect: blur)
        overlay.tag = privacyTag
        overlay.frame = window.bounds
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
