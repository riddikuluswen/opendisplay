import Combine
import CoreMotion
import UIKit

final class ReceiverAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if session.role == .windowApplication {
            configuration.delegateClass = ReceiverOrientation.self
        }
        return configuration
    }

    // iOS 27 queries the window scene delegate. Older releases query the app.
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        (window?.windowScene?.delegate as? ReceiverOrientation)?.supportedOrientations ?? .all
    }
}

@MainActor
final class ReceiverOrientation: NSObject, UIWindowSceneDelegate, ObservableObject {
    @Published private(set) var suggestedOrientation: UIInterfaceOrientation?

    private weak var windowScene: UIWindowScene?
    private var lockedOrientation: UIInterfaceOrientation?
    private var lastPhysicalOrientation: UIInterfaceOrientation?
    private var initialOrientationDeadline: TimeInterval?
    private var orientationObserver: AnyCancellable?
    private var dismissSuggestion: Task<Void, Never>?
    private let motion = CMMotionManager()
    private var hasMotionSample = false

    var supportedOrientations: UIInterfaceOrientationMask { lockedOrientation?.mask ?? .all }

    func supportedInterfaceOrientations(for windowScene: UIWindowScene) -> UIInterfaceOrientationMask {
        supportedOrientations
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        guard #available(iOS 16, *), let scene = scene as? UIWindowScene,
              scene.traitCollection.userInterfaceIdiom == .phone,
              orientationObserver == nil else { return }
        windowScene = scene

        let device = UIDevice.current
        device.beginGeneratingDeviceOrientationNotifications()
        lastPhysicalOrientation = device.orientation.interfaceOrientation

        if lockedOrientation == nil {
            let initialOrientation = scene.effectiveGeometry.interfaceOrientation
            lockedOrientation = initialOrientation == .unknown
                ? lastPhysicalOrientation ?? .portrait
                : initialOrientation
            refreshSupportedOrientations(in: scene)
            Log.info("orientation at launch: interface=\(initialOrientation.rawValue), device=\(device.orientation.rawValue)")
            if motion.isDeviceMotionAvailable {
                // Start from a fresh gravity reading even when UIKit reports an old orientation.
                lastPhysicalOrientation = nil
                initialOrientationDeadline = ProcessInfo.processInfo.systemUptime + 0.5
            } else if let physical = lastPhysicalOrientation, physical != lockedOrientation {
                requestRotation(to: physical, in: scene)
            } else if device.orientation == .unknown {
                // The first sensor sample can arrive after the scene becomes active.
                initialOrientationDeadline = ProcessInfo.processInfo.systemUptime + 0.35
            }
        }

        orientationObserver = NotificationCenter.default.publisher(
            for: UIDevice.orientationDidChangeNotification
        )
        .sink { [weak self] _ in
            guard let self, !self.hasMotionSample else { return }
            self.deviceDidRotate(device.orientation)
        }
        startMotionUpdates()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        if orientationObserver != nil {
            orientationObserver?.cancel()
            orientationObserver = nil
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        motion.stopDeviceMotionUpdates()
        hasMotionSample = false
        initialOrientationDeadline = nil
        clearSuggestion()
    }

    private func startMotionUpdates() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
            guard let self, self.motion.isDeviceMotionActive, let gravity = sample?.gravity else { return }
            self.hasMotionSample = true
            // Ignore a flat or diagonal pose until an edge points down clearly.
            let horizontal = abs(gravity.x)
            let vertical = abs(gravity.y)
            if horizontal > 0.65, horizontal - vertical > 0.18 {
                self.deviceDidRotate(gravity.x < 0 ? .landscapeLeft : .landscapeRight)
            } else if gravity.y < -0.65, vertical - horizontal > 0.18 {
                self.deviceDidRotate(.portrait)
            }
        }
    }

    private func deviceDidRotate(_ physicalOrientation: UIDeviceOrientation) {
        guard let target = physicalOrientation.interfaceOrientation,
              target != lastPhysicalOrientation else { return }
        lastPhysicalOrientation = target
        clearSuggestion()

        if let deadline = initialOrientationDeadline {
            initialOrientationDeadline = nil
            if target != lockedOrientation, #available(iOS 16, *), let scene = windowScene,
               ProcessInfo.processInfo.systemUptime < deadline {
                requestRotation(to: target, in: scene)
                return
            }
        }
        guard target != lockedOrientation else { return }

        suggestedOrientation = target
        Log.info("orientation suggestion: \(target.rawValue)")
        dismissSuggestion = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 3_000_000_000) }
            catch { return }
            self?.suggestedOrientation = nil
            Log.info("orientation suggestion expired")
        }
    }

    func acceptSuggestion() {
        guard #available(iOS 16, *), let scene = windowScene,
              let target = suggestedOrientation else { return }
        clearSuggestion()
        requestRotation(to: target, in: scene)
    }

    @available(iOS 16, *)
    private func requestRotation(to target: UIInterfaceOrientation, in scene: UIWindowScene) {
        let previous = lockedOrientation
        lockedOrientation = target
        Log.info("orientation requested: \(target.rawValue)")
        refreshSupportedOrientations(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target.mask)) { [weak self, weak scene] error in
            guard let self, let scene, self.lockedOrientation == target else { return }
            self.lockedOrientation = previous
            self.refreshSupportedOrientations(in: scene)
            Log.info("orientation request denied: \(error.localizedDescription)")
        }
    }

    private func clearSuggestion() {
        dismissSuggestion?.cancel()
        dismissSuggestion = nil
        suggestedOrientation = nil
    }

    @available(iOS 16, *)
    private func refreshSupportedOrientations(in scene: UIWindowScene) {
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
    }
}

private extension UIDeviceOrientation {
    var interfaceOrientation: UIInterfaceOrientation? {
        switch self {
        case .portrait: return .portrait
        // Device and interface orientations name which edge faces up differently.
        case .landscapeLeft: return .landscapeRight
        case .landscapeRight: return .landscapeLeft
        default: return nil
        }
    }
}

private extension UIInterfaceOrientation {
    var mask: UIInterfaceOrientationMask {
        switch self {
        case .portrait: return .portrait
        case .portraitUpsideDown: return .portraitUpsideDown
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        default: return .all
        }
    }
}
