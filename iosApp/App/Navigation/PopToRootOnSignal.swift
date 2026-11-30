import SwiftUI
import UIKit

/// Hidden helper that, when its `signal` token changes, walks up to the
/// nearest UINavigationController and calls `popToRootViewController`. Used
/// to give SwiftUI tabs the iOS-standard "tap a tab to return to its root"
/// behaviour without throwing away the tab's root view itself (an `.id()`
/// reset would tear down the whole subtree, including the root, which the
/// user did NOT want).
struct PopToRootOnSignal: UIViewControllerRepresentable {
    let signal: UUID
    var onRootSelection: (() -> Void)? = nil
    typealias UIViewControllerType = PopToRootViewController

    func makeUIViewController(context: Context) -> PopToRootViewController {
        let vc = PopToRootViewController()
        vc.lastSignal = signal
        return vc
    }

    func updateUIViewController(_ uiViewController: PopToRootViewController, context: Context) {
        guard uiViewController.lastSignal != signal else { return }
        uiViewController.lastSignal = signal
        // popToRoot must run after the current SwiftUI update cycle so the
        // navigation stack is in a stable state.
        let onRootSelection = self.onRootSelection
        DispatchQueue.main.async {
            uiViewController.popNavigationToRoot(onRootSelection: onRootSelection)
        }
    }
}

final class PopToRootViewController: UIViewController {
    var lastSignal: UUID?

    func popNavigationToRoot(onRootSelection: (() -> Void)? = nil) {
        guard let nav = navigationControllerInChain else { return }
        if nav.viewControllers.count > 1 {
            nav.popToRootViewController(animated: true)
        } else if nav.transitionCoordinator == nil, nav.presentedViewController == nil {
            // A reselect while already at the root may open a root-only action.
            // Never present it during a push/pop or on top of another sheet.
            onRootSelection?()
        }
    }

    private var navigationControllerInChain: UINavigationController? {
        var node: UIViewController? = parent ?? self
        while let v = node {
            if let nav = v as? UINavigationController { return nav }
            if let nav = v.navigationController { return nav }
            node = v.parent
        }
        return nil
    }
}

extension View {
    /// Whenever `signal` changes, asks the enclosing UINavigationController
    /// to pop back to its root view controller. The root view itself is NOT
    /// rebuilt — only pushed sub-pages are popped (and thus deinit'd).
    func popsToRootWhen(signal: UUID) -> some View {
        background(PopToRootOnSignal(signal: signal))
    }
}
