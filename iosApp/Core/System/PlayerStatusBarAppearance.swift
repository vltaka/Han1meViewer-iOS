import SwiftUI
import UIKit

// Capture the app's appearance above NavigationStack. A playback destination
// can then request light system status text without recoloring its content.
private struct AppContentColorSchemeKey: EnvironmentKey {
    static let defaultValue: ColorScheme? = nil
}

private struct PlayerStatusBarInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Captured before the playback page extends under the system status bar.
    /// Only interactive content uses this inset; video/backgrounds stay edge-to-edge.
    var playerStatusBarInset: CGFloat {
        get { self[PlayerStatusBarInsetKey.self] }
        set { self[PlayerStatusBarInsetKey.self] = newValue }
    }

    var appContentColorScheme: ColorScheme? {
        get { self[AppContentColorSchemeKey.self] }
        set { self[AppContentColorSchemeKey.self] = newValue }
    }
}

struct AppContentAppearanceScope: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.environment(\.appContentColorScheme, colorScheme)
    }
}

private struct PlayerStatusBarAppearance: ViewModifier {
    let isFullscreen: Bool
    @Environment(\.appContentColorScheme) private var appColorScheme
    @Environment(\.colorScheme) private var inheritedColorScheme

    func body(content: Content) -> some View {
        GeometryReader { safeArea in
            content
                .environment(\.colorScheme, appColorScheme ?? inheritedColorScheme)
                .environment(\.playerStatusBarInset, isFullscreen ? 0 : safeArea.safeAreaInsets.top)
                // Extend the actual page, not a colored status-bar overlay.
                // Read the inset above this modifier so controls can still avoid it.
                .ignoresSafeArea(.container, edges: isFullscreen ? .all : .top)
                .background(PlayerStatusBarStyleBridge())
        }
    }
}

/// With the navigation bar hidden, its toolbar color scheme cannot reliably
/// set status text. Give only the pushed page's UIKit controller a dark chrome
/// appearance; the SwiftUI content keeps the app appearance captured above.
private struct PlayerStatusBarStyleBridge: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> StatusBarStyleController {
        StatusBarStyleController()
    }

    func updateUIViewController(_ controller: StatusBarStyleController, context: Context) {
        controller.applyAppearanceIfVisible()
    }

    final class StatusBarStyleController: UIViewController {
        private weak var styledController: UIViewController?
        private var originalStyle: UIUserInterfaceStyle = .unspecified
        private var isVisible = false

        override func loadView() {
            view = UIView()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            isVisible = true
            applyAppearanceIfVisible()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyAppearanceIfVisible()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            applyAppearanceIfVisible()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            isVisible = false
            restoreAppearance()
        }

        func applyAppearanceIfVisible() {
            guard isVisible, let page = enclosingNavigationPage else { return }
            if styledController !== page {
                restoreAppearance()
                styledController = page
                originalStyle = page.overrideUserInterfaceStyle
            }
            guard page.overrideUserInterfaceStyle != .dark else { return }
            page.overrideUserInterfaceStyle = .dark
            refreshStatusBar(for: page)
        }

        private func restoreAppearance() {
            guard let page = styledController else { return }
            if page.overrideUserInterfaceStyle == .dark {
                page.overrideUserInterfaceStyle = originalStyle
                refreshStatusBar(for: page)
            }
            styledController = nil
        }

        private var enclosingNavigationPage: UIViewController? {
            var node = parent
            while let controller = node {
                if let navigation = controller.parent as? UINavigationController {
                    return navigation.topViewController === controller ? controller : nil
                }
                node = controller.parent
            }
            return nil
        }

        private func refreshStatusBar(for page: UIViewController) {
            page.setNeedsStatusBarAppearanceUpdate()
            page.navigationController?.setNeedsStatusBarAppearanceUpdate()
            page.viewIfLoaded?.window?.rootViewController?.setNeedsStatusBarAppearanceUpdate()
        }
    }
}

extension View {
    func playerStatusBarAppearance(isFullscreen: Bool) -> some View {
        modifier(PlayerStatusBarAppearance(isFullscreen: isFullscreen))
    }
}
