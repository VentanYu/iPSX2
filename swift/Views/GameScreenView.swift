// GameScreenView.swift — Unified game screen (Metal + Virtual Pad + Menu)
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

struct GameScreenView: View {
    private enum PanelPage {
        case main
        case saveStates
    }

    private enum PanelItem: String {
        case resume
        case restart
        case exit
        case backToLibrary
        case quickLoad
        case quickSave
        case saveStates
        case fastForward
        case slowMotion
        case virtualPad
        case fullScreen
        case osd
    }

    @State private var appState = AppState.shared
    @State private var settings = SettingsStore.shared
    @State private var gamepad = GamepadObserver.shared
    @State private var showPanel = false
    @State private var panelPage: PanelPage = .main
    @State private var mainFocus: PanelItem = .resume
    @State private var saveFocusSlot = 1
    @State private var limiter: iPSX2LimiterMode = .normal
    @State private var isLandscapeNow = false
    @State private var panelBanner: String? = nil
    @State private var quickLoadPending = false
    @State private var showExitConfirmation = false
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
                    Color.black.opacity(0.2)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { closePanel() }
                        .transition(.opacity)
                        .zIndex(1)

                    Color.black.opacity(0.5)
                        .padding([.vertical, .trailing], -100)
                        .blur(radius: 50)
                        .frame(width: panelWidth)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .zIndex(2)

                    sideMenuPanel(
                        width: panelWidth,
                        topInset: geo.safeAreaInsets.top,
                        bottomInset: geo.safeAreaInsets.bottom,
                        isLandscape: isLandscape
                    )
                    .transition(PanelTransition())
                    .zIndex(3)
                }
            }
            .animation(.smooth(), value: showPanel)
            .onChange(of: geo.size, initial: true) { _, newSize in
                isLandscapeNow = newSize.width > newSize.height
            }
        }
        .onChange(of: settings.fullScreen) { _, newValue in
            iPSX2Bridge.setFullScreen(newValue)
        }
        .confirmationDialog(
            "Quit Game?",
            isPresented: $showExitConfirmation,
            titleVisibility: .visible
        ) {
            Button("Quit", role: .destructive) {
                quitGame()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will shut down the running game. All unsaved progress will be lost.")
        }
        .onChange(of: showPanel) { _, _ in
            syncPausedState()
        }
        .onChange(of: gamepad.homePressCount) { _, _ in
            togglePanelFromGamepad()
        }
        .onChange(of: gamepad.uiActionCount) { _, _ in
            handleGamepadAction()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("iPSX2SaveStateSaved"))) { _ in
            guard showPanel, panelPage == .main else { return }
            flashBanner("Saved")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("iPSX2SaveStateLoaded"))) { note in
            guard quickLoadPending else { return }
            quickLoadPending = false
            let ok = (note.userInfo?["success"] as? NSNumber)?.boolValue ?? false
            guard showPanel, panelPage == .main else { return }
            if ok {
                closePanel()
            } else {
                flashBanner("Load failed")
            }
        }
        .onAppear {
            limiter = iPSX2Bridge.limiterMode()
            if settings.osdPreset != .off { lastOsdPreset = settings.osdPreset }
            iPSX2Bridge.setFullScreen(settings.fullScreen)
            syncPausedState()
        }
        .onChange(of: settings.osdPreset) { _, newValue in
            if newValue != .off { lastOsdPreset = newValue }
        }
    }

    private func menuOverlay(isLandscape: Bool) -> some View {
        VStack {
            // A controller with a Home button opens the panel with it, so the on-screen
            // button would be redundant. Controllers without Home keep the button.
            let showMenu = !gamepad.hasHomeButtonController && !showPanel
            HStack {
                Spacer()
                if showMenu {
                    menuButton
                        .transition(.scale(0.7).combined(with: .opacity))
                }
            }
            .padding(.top, isLandscape ? 8 : 4)
            .padding(.trailing, isLandscape ? 8 : 4)
            .animation(.smooth, value: showMenu)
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

    // MARK: - Side panel state

    /// The emulator pause state is derived solely from the UI: the game is paused exactly when
    /// the panel is on screen, and running otherwise.
    private func syncPausedState() {
        iPSX2Bridge.setPaused(showPanel)
    }

    private func openPanel() {
        guard !showPanel else { return }
        panelPage = .main
        let items = mainItems(isLandscape: isLandscapeNow)
        mainFocus = resolvedMainFocus(in: items)
        showPanel = true
    }

    private func closePanel() {
        guard showPanel else { return }
        showPanel = false
        panelPage = .main
    }

    private func backToMainPanel() {
        panelPage = .main
    }

    private func togglePanelFromGamepad() {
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

    // MARK: - Main panel items

    private func mainItems(isLandscape: Bool) -> [PanelItem] {
        var items: [PanelItem] = [.resume]
        if appState.runningGamePath != nil, appState.runningGameName != nil {
            items.append(.restart)
        }
        items += [.exit, .backToLibrary, .quickLoad, .quickSave, .saveStates, .fastForward, .slowMotion, .virtualPad]
        if isLandscape { items.append(.fullScreen) }
        items.append(.osd)
        return items
    }

    private func resolvedMainFocus(in items: [PanelItem]) -> PanelItem {
        items.contains(mainFocus) ? mainFocus : (items.first ?? .resume)
    }

    private func shouldInsertDivider(before item: PanelItem) -> Bool {
        item == .quickLoad || item == .fastForward || item == .virtualPad
    }

    private var osdBinding: Binding<Bool> {
        Binding(
            get: { settings.osdPreset != .off },
            set: { on in settings.osdPreset = on ? lastOsdPreset : .off }
        )
    }

    private func performMainItem(_ item: PanelItem) {
        switch item {
        case .resume:
            closePanel()
        case .restart:
            if let path = appState.runningGamePath, let title = appState.runningGameName {
                closePanel()
                appState.shutdownAndBoot(path: path, title: title)
            }
        case .exit:
            showExitConfirmation = true
        case .backToLibrary:
            closePanel()
            appState.returnToMenu()
        case .quickLoad:
            quickLoadPending = true
            iPSX2Bridge.loadState(fromSlot: 1, backup: false)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .quickSave:
            iPSX2Bridge.saveState(toSlot: 1)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .saveStates:
            panelPage = .saveStates
        case .fastForward:
            setLimiter(limiter == .turbo ? .normal : .turbo)
        case .slowMotion:
            setLimiter(limiter == .slowMotion ? .normal : .slowMotion)
        case .virtualPad:
            settings.padVisible.toggle()
        case .fullScreen:
            settings.fullScreen.toggle()
        case .osd:
            osdBinding.wrappedValue.toggle()
        }
    }

    private func quitGame() {
        showExitConfirmation = false
        closePanel()
        iPSX2Bridge.requestVMStop()
        appState.runningGameName = nil
        appState.runningGamePath = nil
        appState.returnToMenu()
    }

    private func handleGamepadAction() {
        guard showPanel, panelPage == .main else { return }
        guard let action = gamepad.consumeLastAction() else { return }

        if showExitConfirmation {
            if action == .confirm {
                quitGame()
            } else if action == .back {
                showExitConfirmation = false
            }
            return
        }

        let items = mainItems(isLandscape: isLandscapeNow)
        guard !items.isEmpty else { return }
        let current = resolvedMainFocus(in: items)
        let index = items.firstIndex(of: current) ?? 0

        switch action {
        case .up:
            mainFocus = items[(index - 1 + items.count) % items.count]
        case .down:
            mainFocus = items[(index + 1) % items.count]
        case .confirm:
            mainFocus = current
            performMainItem(current)
        case .back:
            closePanel()
        case .save, .delete:
            break
        }
    }

    // MARK: - Side panel views

    private func sideMenuPanel(width: CGFloat, topInset: CGFloat, bottomInset: CGFloat, isLandscape: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if panelPage == .saveStates {
                    Button {
                        backToMainPanel()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.headline.weight(.semibold))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    Text("Save States")
                        .font(.title3.weight(.semibold))
                } else {
                    Text("Menu")
                        .font(.title3.weight(.semibold))
                }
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

            if panelPage == .saveStates {
                SaveStatePanelView(
                    focusSlot: $saveFocusSlot,
                    bottomInset: bottomInset,
                    onLoaded: { closePanel() },
                    onBack: { backToMainPanel() }
                )
            } else {
                mainPanelList(isLandscape: isLandscape, bottomInset: bottomInset)
                    .overlay(alignment: .top) {
                        if let panelBanner {
                            Text(panelBanner)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.thinMaterial, in: Capsule())
                                .transition(.move(edge: .top).combined(with: .opacity))
                                .padding(.top, 4)
                        }
                    }
                    .animation(.snappy, value: panelBanner)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .ignoresSafeArea()
    }

    private func mainPanelList(isLandscape: Bool, bottomInset: CGFloat) -> some View {
        let items = mainItems(isLandscape: isLandscape)
        let focused = resolvedMainFocus(in: items)

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items, id: \.self) { item in
                        if shouldInsertDivider(before: item) {
                            sectionDivider
                        }
                        mainRow(item, focused: gamepad.isConnected && focused == item)
                            .id(item)
                    }
                }
                .padding(.bottom, bottomInset + 16)
            }
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(focused, anchor: .center)
                }
            }
            .onChange(of: mainFocus) { _, newValue in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func mainRow(_ item: PanelItem, focused: Bool) -> some View {
        switch item {
        case .resume:
            actionRow("Resume", systemImage: "play.fill", focused: focused) {
                performMainItem(.resume)
            }
        // Several settings only take effect on a fresh boot. Without this the only way to
        // get one was to leave the game, stop the VM and start it again from the library.
        case .restart:
            actionRow("Restart", systemImage: "arrow.clockwise", focused: focused) {
                performMainItem(.restart)
            }
        case .exit:
            actionRow("Quit Game", systemImage: "power", focused: focused) {
                performMainItem(.exit)
            }
        case .backToLibrary:
            actionRow("Back to Library", systemImage: "list.bullet", focused: focused) {
                performMainItem(.backToLibrary)
            }
        // [S2] Quick slot 1 is here so the common case is one tap without opening a page;
        // the Save States page is for choosing a slot and seeing thumbnails.
        case .quickLoad:
            actionRow("Quick Load", systemImage: "tray.and.arrow.down", focused: focused) {
                performMainItem(.quickLoad)
            }
        case .quickSave:
            actionRow("Quick Save", systemImage: "tray.and.arrow.up", focused: focused) {
                performMainItem(.quickSave)
            }
        case .saveStates:
            actionRow("Save States…", systemImage: "square.stack", focused: focused) {
                performMainItem(.saveStates)
            }
        // [SPEED] Fast-forward and slow-motion are toggles rather than a picker: during play
        // you want one tap to go fast and one tap to come back, not a menu of four modes.
        // Selecting one clears the other, since the limiter holds a single mode.
        case .fastForward:
            toggleRow("Fast Forward", systemImage: "forward.fill", isOn: Binding(
                get: { limiter == .turbo },
                set: { on in setLimiter(on ? .turbo : .normal) }
            ), focused: focused)
        case .slowMotion:
            toggleRow("Slow Motion", systemImage: "backward.fill", isOn: Binding(
                get: { limiter == .slowMotion },
                set: { on in setLimiter(on ? .slowMotion : .normal) }
            ), focused: focused)
        case .virtualPad:
            toggleRow("Virtual Pad", systemImage: "gamecontroller", isOn: $settings.padVisible, focused: focused)
        case .fullScreen:
            toggleRow("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right", isOn: $settings.fullScreen, focused: focused)
        // Turning the overlay back on restores whatever preset was last chosen in Settings,
        // rather than dropping to Simple and quietly discarding the user's selection.
        case .osd:
            toggleRow("OSD", systemImage: "speedometer", isOn: osdBinding, focused: focused)
        }
    }

    private func toggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>, focused: Bool) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: systemImage)
        }
        .toggleStyle(.switch)
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .panelRowHighlight(focused)
    }

    private func actionRow(_ title: String, systemImage: String, focused: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .panelRowHighlight(focused)
    }

    private var sectionDivider: some View {
        Divider()
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
    }

    private func flashBanner(_ text: String) {
        panelBanner = text
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            if panelBanner == text { panelBanner = nil }
        }
    }
}

private extension View {
    func panelRowHighlight(_ focused: Bool) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(focused ? Color.accentColor.opacity(0.22) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(focused ? Color.accentColor : Color.clear, lineWidth: 2)
            )
            .padding(.horizontal, 8)
    }
}

private struct PanelTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        let isIdentity = phase == .identity
        content
            .offset(x: isIdentity ? 0 : 150)
            .opacity(isIdentity ? 1 : 0)
            .blur(radius: isIdentity ? 0 : 5)
            .scaleEffect(isIdentity ? 1 : 0.9)
    }
}
