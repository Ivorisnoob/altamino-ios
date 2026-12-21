import SwiftUI
import UIKit

/// The app is portrait; full-screen video turns it sideways. The Info.plist allows landscape so
/// that's possible, and this decides when.
@MainActor
enum Orientation {
    private(set) static var allowed: UIInterfaceOrientationMask = .portrait

    /// Allows `mask` and turns the screen to it.
    static func lock(_ mask: UIInterfaceOrientationMask) {
        allowed = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { Orientation.allowed }
    }
}
