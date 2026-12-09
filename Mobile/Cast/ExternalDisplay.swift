import AVFoundation
import UIKit
import UserNotifications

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
    /// The AirPlay device the sound goes to (« Salon »), with or without the picture.
    private(set) var soundName: String?
    /// Screen mirroring shows this screen as it is: iOS 27 gives no second screen to take over (seen on a Samsung
    /// The Frame and an Apple TV, 2026-11-29), so the player keeps its picture clean instead.
    private(set) var isMirrored = UIScreen.main.isCaptured

    private init() {
        soundName = Self.airPlayRouteName()
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.soundName = Self.airPlayRouteName() }
        }
        NotificationCenter.default.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isMirrored = UIScreen.main.isCaptured }
        }
    }

    /// Reads the sound route again: an AirPlay route chosen before the film opened sends no change notification, so
    /// the name kept since launch could stay empty and the picture never followed the sound.
    func refreshSoundRoute() {
        soundName = Self.airPlayRouteName()
    }

    private static func airPlayRouteName() -> String? {
        airPlayRoute()?.name
    }

    /// The AirPlay device the sound goes to: its route's id (stays while the device keeps its name) and its name.
    nonisolated static func airPlayRoute() -> (id: String, name: String)? {
        AVAudioSession.sharedInstance().currentRoute.outputs.first { $0.portType == .airPlay }.map { ($0.uid, $0.portName) }
    }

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
        screenName = Self.airPlayRouteName() ?? "la TV"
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

final class PlaidMobileAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Set before launch ends, so a reminder tapped while the app was closed still opens its series (ADR 0075).
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let route = ReminderCenter.route(from: response.notification.request.content.userInfo) else { return }
        await MainActor.run { ReminderCenter.shared.tapped = route }
    }

    /// The system settings' « Réglages des notifications de Plaid » link opens Plaid's Notifications page.
    func userNotificationCenter(_ center: UNUserNotificationCenter, openSettingsFor notification: UNNotification?) {
        Task { @MainActor in ReminderCenter.shared.showsSettings = true }
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowExternalDisplayNonInteractive {
            configuration.delegateClass = ExternalDisplaySceneDelegate.self
        }
        return configuration
    }
}

