import UIKit

/// The app delegate, for the one thing that must happen before launch finishes: creating the
/// trip recorder, so a background relaunch by visit monitoring delivers its visit. Installed
/// in `SallyApp` with `@UIApplicationDelegateAdaptor`.
///
/// Scenes stay with the Info.plist manifest; this delegate does not configure them.
final class SallyAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        TripRecorder.shared.wake()
        return true
    }
}
