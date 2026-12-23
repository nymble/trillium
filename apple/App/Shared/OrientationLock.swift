// Copyright (C) 2026 Paul Lambert
// SPDX-License-Identifier: GPL-3.0-or-later OR LicenseRef-Commercial
//
// Per-instrument orientation lock (iPhone and iPad). The landing screen and
// the Instruments grid rotate freely; an instrument can lock the interface
// while it is open, to the orientation it opened in, to landscape or to
// portrait, and unlocks when it closes. The app delegate answers UIKit's
// supported-orientation query with the current lock.

#if os(iOS)
import SwiftUI
import UIKit

enum OrientationLock {
    enum Mode {
        /// Keep whichever orientation the instrument opened in.
        case current
        case landscape
        case portrait
    }

    /// What the app allows when nothing is locked (matches Info.plist).
    static var unlocked: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    private(set) static var mask: UIInterfaceOrientationMask = unlocked

    static func lock(_ mode: Mode) {
        switch mode {
        case .current:
            mask = activeScene.map { single($0.interfaceOrientation) } ?? unlocked
        case .landscape:
            mask = .landscape
        case .portrait:
            mask = .portrait
        }
        apply()
    }

    static func unlock() {
        mask = unlocked
        apply()
    }

    private static func single(_ o: UIInterfaceOrientation) -> UIInterfaceOrientationMask {
        switch o {
        case .portrait: return .portrait
        case .portraitUpsideDown: return .portraitUpsideDown
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        default:
            // Not yet known: lock to the shape of the screen instead.
            guard let s = activeScene else { return unlocked }
            return s.coordinateSpace.bounds.width > s.coordinateSpace.bounds.height ? .landscape : .portrait
        }
    }

    private static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private static func apply() {
        guard let scene = activeScene else { return }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
}

final class TrilliumAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
#endif
