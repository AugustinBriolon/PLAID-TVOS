import AVFoundation
import UIKit

/// AirPlay to any Apple TV, Plaid or not (ADR 0060): once screen mirroring is on, the player's video leaves the phone
/// and fills the TV, as VLC does; the phone keeps the controls. Without a video playing the TV mirrors the phone again.
@MainActor @Observable
final class ExternalDisplay {
    static let shared = ExternalDisplay()

    /// The AirPlay screen's name while the video is on it (« Salon »), else nil.
    private(set) var screenName: String?
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var scene: UIWindowScene?
    /// The player's video view, while a player is open.
    @ObservationIgnored var video: UIView? { didSet { update() } }

    var isActive: Bool { screenName != nil }

    func connect(_ scene: UIWindowScene) {
        self.scene = scene
        update()
    }

    func disconnect() {
        scene = nil
        update()
    }

    private func update() {
        guard let scene, let video else {
            window?.isHidden = true // hiding our window gives the TV back to mirroring
            window = nil
            screenName = nil
            return
        }
        let window = self.window ?? UIWindow(windowScene: scene)
        let root = UIViewController()
        root.view.backgroundColor = .black
        video.removeFromSuperview()
        video.frame = root.view.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        root.view.addSubview(video)
        window.rootViewController = root
        window.isHidden = false
        self.window = window
        screenName = AVAudioSession.sharedInstance().currentRoute.outputs
            .first { $0.portType == .airPlay }?.portName ?? "la TV"
    }
}

/// Receives the AirPlay mirroring screen (declared by `PlaidMobileAppDelegate`).
final class ExternalDisplaySceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        MainActor.assumeIsolated { ExternalDisplay.shared.connect(scene) }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        MainActor.assumeIsolated { ExternalDisplay.shared.disconnect() }
    }
}

final class PlaidMobileAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive {
            configuration.delegateClass = ExternalDisplaySceneDelegate.self
        }
        return configuration
    }
}
