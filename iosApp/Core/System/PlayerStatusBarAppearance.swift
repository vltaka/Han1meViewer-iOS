import SwiftUI
import UIKit

// Capture the app's appearance above NavigationStack. The legacy playback
// status-bar workaround can then preserve the content's original theme.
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

    func body(content: Content) -> some View {
        GeometryReader { safeArea in
            content
                .environment(\.playerStatusBarInset, isFullscreen ? 0 : safeArea.safeAreaInsets.top)
                // Extend the actual page, not a colored status-bar overlay.
                // Read the inset above this modifier so controls can still avoid it.
                .ignoresSafeArea(.container, edges: isFullscreen ? .all : .top)
                .modifier(LegacyPlayerStatusBarAppearance())
        }
    }
}

/// Keep the UIKit override and its compensating SwiftUI theme together.
/// Modern systems must inherit both appearances without either legacy override.
private struct LegacyPlayerStatusBarAppearance: ViewModifier {
    @Environment(\.appContentColorScheme) private var appColorScheme
    @Environment(\.colorScheme) private var inheritedColorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .environment(\.colorScheme, appColorScheme ?? inheritedColorScheme)
                .background {
                    LegacyPlayerStatusBarStyleBridge()
                }
        }
    }
}

/// Before iOS 26, a hidden navigation bar cannot reliably set status text
/// through its toolbar color scheme. Restrict this dark-chrome workaround to
/// those systems; modern status-bar adaptation keeps the page's native traits.
private struct LegacyPlayerStatusBarStyleBridge: UIViewControllerRepresentable {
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
