import CarPlay
import UIKit

/// The CarPlay scene, declared in Info.plist (`CPTemplateApplicationSceneSessionRoleApplication`).
/// Kept thin: each connection gets its own `CarPlayCoordinator`, which owns every template
/// and is dropped on disconnect, so a reconnect always starts clean.
///
/// The car can launch Sally's process with no phone scene, so nothing here relies on the
/// SwiftUI app having appeared; the coordinator starts the shared `AppModel` itself.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var coordinator: CarPlayCoordinator?

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        coordinator?.disconnect()
        let coordinator = CarPlayCoordinator(interfaceController: interfaceController, scene: templateApplicationScene)
        self.coordinator = coordinator
        coordinator.connect()
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        coordinator?.disconnect()
        coordinator = nil
    }
}
