// GamepadObserver.swift — Tracks connected controllers and their Home button
// SPDX-License-Identifier: GPL-3.0+

import GameController
import Observation

/// Observes physical game controllers through GameController so the in-game screen can hide its
/// Menu button only when a controller can actually open the panel with its Home button.
@Observable
final class GamepadObserver: @unchecked Sendable {
    static let shared = GamepadObserver()

    /// True when at least one connected controller exposes a Home button.
    private(set) var hasHomeButtonController = false

    /// Incremented every time a connected controller's Home button is pressed down.
    private(set) var homePressCount = 0

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        for controller in GCController.controllers() {
            configure(controller)
        }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .GCControllerDidConnect, object: nil, queue: .main
        ) { [weak self] note in
            guard let controller = note.object as? GCController else { return }
            self?.configure(controller)
        })
        observers.append(center.addObserver(
            forName: .GCControllerDidDisconnect, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        })
    }

    private func configure(_ controller: GCController) {
        // Without a Home button a controller has no way to reopen the panel, so leave the
        // on-screen Menu button visible for it (checked via hasHomeButtonController).
        guard let home = controller.physicalInputProfile.buttons[GCInputButtonHome] else {
            refresh()
            return
        }
        // Deliver input callbacks on the main queue so UI state is only touched there.
        controller.handlerQueue = .main
        // Claim the Home button from the system gesture so presses reach the app.
        home.preferredSystemGestureState = .disabled
        home.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            self?.homePressCount += 1
        }
        refresh()
    }

    private func refresh() {
        hasHomeButtonController = GCController.controllers().contains {
            $0.physicalInputProfile.buttons[GCInputButtonHome] != nil
        }
    }
}
