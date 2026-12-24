// GameScreenView.swift — Unified game screen (Metal + Virtual Pad + Menu)
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

struct GameScreenView: View {
    @State private var appState = AppState.shared
    @State private var settings = SettingsStore.shared
    @State private var gamepad = GamepadObserver.shared
    @State private var fullScreen = false
    @State private var showSaveStates = false
    @State private var showPanel = false
    @State private var limiter: iPSX2LimiterMode = .normal
    /// What the OSD toggle comes back to. Seeded from the stored preset on appear so that a
    /// session which starts with the overlay off still has something to restore.
    @State private var lastOsdPreset: OsdPreset = .simple

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let panelWidth = min(300, geo.size.width * 0.75)

            ZStack(alignment: .trailing) {
                if isLandscape {
                    // Landscape: always use full screen area for Metal + pad
                    // so that pad coordinates match the layout editor exactly.
                    ZStack {
                        MetalGameView()
                        if settings.padVisible {
                            VirtualControllerView(isLandscape: true)
                        }
                        menuOverlay(isLandscape: true)
                    }
                    .ignoresSafeArea()  // Always fullscreen layout in landscape
                } else {
                    // Portrait: Metal top half, pad bottom half, within safe area
                    VStack(spacing: 0) {
                        MetalGameView()
                            .frame(height: geo.size.height / 2)
                        if settings.padVisible {
                            VirtualControllerView()
                                .frame(height: geo.size.height / 2)
                        } else {
                            Spacer()
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        menuOverlay(isLandscape: false)
                    }
                }

                if showPanel {
                    // Dim the whole game area (including the virtual pad) and close on tap.
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { closePanel() }
                        .transition(.opacity)
                        .zIndex(1)

                    sideMenuPanel(
                        width: panelWidth,
                        topInset: geo.safeAreaInsets.top,
                        bottomInset: geo.safeAreaInsets.bottom,
                        isLandscape: isLandscape
                    )
                    .transition(.move(edge: .trailing))
                    .zIndex(2)
                }
            }
            .animation(.easeOut(duration: 0.22), value: showPanel)
        }
        .onChange(of: fullScreen) { _, newValue in
            iPSX2Bridge.setFullScreen(newValue)
        }
        .sheet(isPresented: $showSaveStates) {
            SaveStateView()
        }
        .onChange(of: showPanel) { _, _ in
            syncPausedState()
        }
        .onChange(of: showSaveStates) { _, _ in
            syncPausedState()
        }
        .onChange(of: gamepad.homePressCount) { _, _ in
            togglePanelFromGamepad()
        }
        .onAppear {
            limiter = iPSX2Bridge.limiterMode()
            if settings.osdPreset != .off { lastOsdPreset = settings.osdPreset }
            syncPausedState()
        }
        .onChange(of: settings.osdPreset) { _, newValue in
            if newValue != .off { lastOsdPreset = newValue }
        }
    }

    private func menuOverlay(isLandscape: Bool) -> some View {
        VStack {
            HStack {
                Spacer()
                // A controller with a Home button opens the panel with it, so the on-screen
                // button would be redundant. Controllers without Home keep the button.
                if !gamepad.hasHomeButtonController {
                    menuButton
                }
            }
            .padding(.top, isLandscape ? 8 : 4)
            .padding(.trailing, isLandscape ? 8 : 4)
            Spacer()
        }
    }

    private var menuButton: some View {
        Button {
            openPanel()
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.15), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Menu")
    }

    // MARK: - Side panel

    /// The emulator pause state is derived solely from the UI: the game is paused exactly when
    /// the panel or the save-state sheet is on screen, and running otherwise.
    private func syncPausedState() {
        iPSX2Bridge.setPaused(showPanel || showSaveStates)
    }

    private func openPanel() {
        guard !showPanel, !showSaveStates else { return }
        showPanel = true
    }

    private func closePanel() {
        guard showPanel else { return }
        showPanel = false
    }

    private func togglePanelFromGamepad() {
        // The save-state sheet is modal and pauses on its own; ignore Home while it is up.
        guard !showSaveStates else { return }
        if showPanel {
            closePanel()
        } else {
            openPanel()
        }
    }

    private func setLimiter(_ mode: iPSX2LimiterMode) {
        iPSX2Bridge.setLimiterMode(mode)
        limiter = mode
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func sideMenuPanel(width: CGFloat, topInset: CGFloat, bottomInset: CGFloat, isLandscape: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Menu")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button {
                    closePanel()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Menu")
            }
            .padding(.horizontal, 16)
            .padding(.top, topInset + 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Turning the overlay back on restores whatever preset was last chosen in Settings,
                    // rather than dropping to Simple and quietly discarding the user's selection.
                    toggleRow("OSD", systemImage: "speedometer", isOn: Binding(
                        get: { settings.osdPreset != .off },
                        set: { on in settings.osdPreset = on ? lastOsdPreset : .off }
                    ))
                    toggleRow("Virtual Pad", systemImage: "gamecontroller", isOn: $settings.padVisible)
                    if isLandscape {
                        toggleRow("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right", isOn: $fullScreen)
                    }

                    sectionDivider

                    // [SPEED] Fast-forward and slow-motion are toggles rather than a picker: during play
                    // you want one tap to go fast and one tap to come back, not a menu of four modes.
                    // Selecting one clears the other, since the limiter holds a single mode.
                    toggleRow("Fast Forward", systemImage: "forward.fill", isOn: Binding(
                        get: { limiter == .turbo },
                        set: { on in setLimiter(on ? .turbo : .normal) }
                    ))
                    toggleRow("Slow Motion", systemImage: "backward.fill", isOn: Binding(
                        get: { limiter == .slowMotion },
                        set: { on in setLimiter(on ? .slowMotion : .normal) }
                    ))

                    sectionDivider

                    // [S2] Quick slot 1 is here so the common case is one tap without opening a sheet;
                    // the sheet is for choosing a slot and seeing thumbnails.
                    actionRow("Quick Save", systemImage: "tray.and.arrow.up") {
                        iPSX2Bridge.saveState(toSlot: 1)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    actionRow("Quick Load", systemImage: "tray.and.arrow.down") {
                        iPSX2Bridge.loadState(fromSlot: 1, backup: false)
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    actionRow("Save States…", systemImage: "square.stack") {
                        // Keep the game paused while the sheet is up; closing the sheet resumes it.
                        closePanel()
                        showSaveStates = true
                    }

                    sectionDivider

                    // Several settings only take effect on a fresh boot. Without this the only way to
                    // get one was to leave the game, stop the VM and start it again from the library.
                    if let path = appState.runningGamePath, let title = appState.runningGameName {
                        actionRow("Restart Game", systemImage: "arrow.clockwise") {
                            closePanel()
                            appState.shutdownAndBoot(path: path, title: title)
                        }
                    }
                    actionRow("Back to Menu", systemImage: "list.bullet") {
                        closePanel()
                        appState.returnToMenu()
                    }
                }
                .padding(.bottom, bottomInset + 16)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial)
        .contentShape(Rectangle())
        .ignoresSafeArea()
    }

    private func toggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: systemImage)
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func actionRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var sectionDivider: some View {
        Divider()
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
    }
}
