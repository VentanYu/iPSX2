// GamePanelView.swift — In-game side panel UI (main page + Save States page container)
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

enum GamePanelPage {
    case main
    case saveStates
}

enum PanelItem: String {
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

/// Presentation-only view for the in-game side panel. Gameplay orchestration (pause, actions,
/// controller routing, focus persistence) stays in `GameScreenView`.
struct GamePanelView: View {
    @Binding var panelPage: GamePanelPage
    @Binding var mainFocus: PanelItem
    @Binding var saveFocusSlot: Int

    let width: CGFloat
    let topInset: CGFloat
    let bottomInset: CGFloat
    let isLandscape: Bool
    let items: [PanelItem]
    let focusedItem: PanelItem
    let banner: String?
    let limiter: iPSX2LimiterMode
    let controllerConnected: Bool
    let osdOn: Binding<Bool>
    let padVisible: Binding<Bool>
    let fullScreen: Binding<Bool>

    let onClose: () -> Void
    let onBackToMain: () -> Void
    let onSetLimiter: (iPSX2LimiterMode) -> Void
    let onAction: (PanelItem) -> Void
    let onLoaded: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if panelPage == .saveStates {
                    Button {
                        onBackToMain()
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
                    onClose()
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
                    onLoaded: onLoaded,
                    onBack: onBackToMain
                )
            } else {
                mainPanelList
                    .overlay(alignment: .top) {
                        if let banner {
                            Text(banner)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(.thinMaterial, in: Capsule())
                                .transition(.move(edge: .top).combined(with: .opacity))
                                .padding(.top, 4)
                        }
                    }
                    .animation(.snappy, value: banner)
            }
        }
        .frame(width: width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .ignoresSafeArea()
    }

    private var mainPanelList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items, id: \.self) { item in
                        if Self.shouldInsertDivider(before: item) {
                            sectionDivider
                        }
                        mainRow(item, focused: controllerConnected && focusedItem == item)
                            .id(item)
                    }
                }
                .padding(.bottom, bottomInset + 16)
            }
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(focusedItem, anchor: .center)
                }
            }
            .onChange(of: mainFocus) { _, newValue in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }

    private static func shouldInsertDivider(before item: PanelItem) -> Bool {
        item == .quickLoad || item == .fastForward || item == .virtualPad
    }

    @ViewBuilder
    private func mainRow(_ item: PanelItem, focused: Bool) -> some View {
        switch item {
        case .resume:
            actionRow("Resume", systemImage: "play.fill", focused: focused) {
                onAction(.resume)
            }
        // Several settings only take effect on a fresh boot. Without this the only way to
        // get one was to leave the game, stop the VM and start it again from the library.
        case .restart:
            actionRow("Restart", systemImage: "arrow.clockwise", focused: focused) {
                onAction(.restart)
            }
        case .exit:
            actionRow("Quit Game", systemImage: "power", focused: focused) {
                onAction(.exit)
            }
        case .backToLibrary:
            actionRow("Back to Library", systemImage: "list.bullet", focused: focused) {
                onAction(.backToLibrary)
            }
        // [S2] Quick slot 1 is here so the common case is one tap without opening a page;
        // the Save States page is for choosing a slot and seeing thumbnails.
        case .quickLoad:
            actionRow("Quick Load", systemImage: "tray.and.arrow.down", focused: focused) {
                onAction(.quickLoad)
            }
        case .quickSave:
            actionRow("Quick Save", systemImage: "tray.and.arrow.up", focused: focused) {
                onAction(.quickSave)
            }
        case .saveStates:
            actionRow("Save States…", systemImage: "square.stack", focused: focused) {
                onAction(.saveStates)
            }
        // [SPEED] Fast-forward and slow-motion are toggles rather than a picker: during play
        // you want one tap to go fast and one tap to come back, not a menu of four modes.
        // Selecting one clears the other, since the limiter holds a single mode.
        case .fastForward:
            toggleRow("Fast Forward", systemImage: "forward.fill", isOn: Binding(
                get: { limiter == .turbo },
                set: { on in onSetLimiter(on ? .turbo : .normal) }
            ), focused: focused)
        case .slowMotion:
            toggleRow("Slow Motion", systemImage: "backward.fill", isOn: Binding(
                get: { limiter == .slowMotion },
                set: { on in onSetLimiter(on ? .slowMotion : .normal) }
            ), focused: focused)
        case .virtualPad:
            toggleRow("Virtual Pad", systemImage: "gamecontroller", isOn: padVisible, focused: focused)
        case .fullScreen:
            toggleRow("Full Screen", systemImage: "arrow.up.left.and.arrow.down.right", isOn: fullScreen, focused: focused)
        // Turning the overlay back on restores whatever preset was last chosen in Settings,
        // rather than dropping to Simple and quietly discarding the user's selection.
        case .osd:
            toggleRow("OSD", systemImage: "speedometer", isOn: osdOn, focused: focused)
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
