import SwiftUI
import UIKit

extension View {
    /// The ink of the clock and battery while this screen is in front: `.light` for art that
    /// is light at the top (dark text), `.dark` for art that is dark there (light text), nil
    /// to leave it to the system.
    ///
    /// Art runs under the status bar, and the system cannot be trusted with it: iOS picks the
    /// text colour by sampling what is behind, which puts white on a pale coral sky, and a
    /// forced scheme in Settings overrules every screen. So a screen with art says which it is.
    func statusBarInk(on art: ColorScheme?) -> some View {
        modifier(StatusBarInkModifier(art: art))
    }
}

private struct StatusBarInkModifier: ViewModifier {
    let art: ColorScheme?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { StatusBarInk.shared.show(art, for: id) }
            .onChange(of: art) { _, art in StatusBarInk.shared.update(art, for: id) }
            .onDisappear { StatusBarInk.shared.remove(id) }
    }
}

/// Owns the status bar's style through a clear window of its own above the app's: the one
/// place UIKit lets the style be set outright, whatever SwiftUI's controllers ask for. The
/// window takes no touches, is never key, is hidden from VoiceOver, and is gone while no
/// screen on show has asked for an ink.
private final class StatusBarInk {
    static let shared = StatusBarInk()

    /// Screens on show that asked, oldest first. The last to appear is in front.
    private var requests: [(id: UUID, art: ColorScheme?)] = []
    private var window: InkWindow?

    func show(_ art: ColorScheme?, for id: UUID) {
        requests.removeAll { $0.id == id }
        requests.append((id, art))
        apply()
    }

    func update(_ art: ColorScheme?, for id: UUID) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        requests[index].art = art
        apply()
    }

    func remove(_ id: UUID) {
        requests.removeAll { $0.id == id }
        apply()
    }

    private func apply() {
        guard let art = requests.last?.art else {
            window?.isHidden = true
            return
        }
        guard let window = window ?? makeWindow() else { return }
        self.window = window
        window.controller.style = art == .dark ? .lightContent : .darkContent
        window.isHidden = false
    }

    private func makeWindow() -> InkWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.session.role == .windowApplication }.map(InkWindow.init(scene:))
    }
}

private final class InkWindow: UIWindow {
    let controller = InkController()

    init(scene: UIWindowScene) {
        super.init(windowScene: scene)
        windowLevel = .normal + 1
        backgroundColor = .clear
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        rootViewController = controller
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("InkWindow is made in code") }

    override var canBecomeKey: Bool { false }
}

private final class InkController: UIViewController {
    var style: UIStatusBarStyle = .default {
        didSet { if style != oldValue { setNeedsStatusBarAppearanceUpdate() } }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { style }
}
