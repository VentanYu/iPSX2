// PanelStyle.swift — Shared metrics, label style, and row tones for the in-game panel
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

enum PanelMetrics {
    /// Native switch height, used as the reference content height for all main rows.
    static let toggleContentHeight: CGFloat = 31
    static let rowVerticalPadding: CGFloat = 8
    static let rowLeadingPadding: CGFloat = 14
    static let rowTrailingPadding: CGFloat = 11
    /// Main panel row height (toggle height + vertical padding), shared by capsule and secondary radius.
    static let rowHeight: CGFloat = toggleContentHeight + rowVerticalPadding * 2
    static let highlightRadius: CGFloat = rowHeight / 2
    static let iconSide: CGFloat = 22
    static let thumbnailCornerRadius: CGFloat = 16
}

/// Visual state of a panel row. Confirming is the inline "press again" destructive state.
enum PanelRowTone {
    case normal
    case destructive
    case confirming

    var foreground: Color {
        switch self {
        case .normal: return .primary
        case .destructive: return .red
        case .confirming: return .white
        }
    }

    func fill(focused: Bool) -> Color {
        switch self {
        case .normal:
            return focused ? Color.accentColor.opacity(0.22) : .clear
        case .destructive:
            return focused ? Color.red.opacity(0.22) : .clear
        case .confirming:
            return .red
        }
    }

    func stroke(focused: Bool) -> Color {
        switch self {
        case .normal:
            return focused ? .accentColor : .clear
        case .destructive:
            return focused ? .red : .clear
        case .confirming:
            return .clear
        }
    }
}

/// Keeps every row icon centered in the same square so titles line up across items.
struct PanelLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.icon
                .frame(width: PanelMetrics.iconSide, height: PanelMetrics.iconSide)
            configuration.title
        }
    }
}

enum PanelRowShape {
    case capsule
    case rounded
}

/// Fill behind a row. The confirming (destructive armed) state sweeps a solid red fill in from
/// the leading edge instead of just snapping the background color.
private struct PanelRowFill<S: InsettableShape>: View {
    let shape: S
    let tone: PanelRowTone
    let focused: Bool

    var body: some View {
        GeometryReader { proxy in
            let sweep = tone == .confirming ? proxy.size.width : 0
            ZStack(alignment: .leading) {
                shape.fill(tone == .confirming ? Color.clear : tone.fill(focused: focused))
                shape.fill(Color.red)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: sweep, height: proxy.size.height)
                    }
            }
            .animation(.snappy(duration: 0.24, extraBounce: 0.04), value: sweep)
        }
    }
}

extension View {
    /// Highlight fill/stroke without extra layout padding.
    @ViewBuilder
    func panelHighlight(focused: Bool, shape: PanelRowShape, tone: PanelRowTone = .normal) -> some View {
        switch shape {
        case .capsule:
            highlighted(as: Capsule(), focused: focused, tone: tone)
        case .rounded:
            highlighted(as: RoundedRectangle(cornerRadius: PanelMetrics.highlightRadius), focused: focused, tone: tone)
        }
    }

    private func highlighted<S: InsettableShape>(as shape: S, focused: Bool, tone: PanelRowTone) -> some View {
        self
            .background(PanelRowFill(shape: shape, tone: tone, focused: focused))
            .overlay(shape.strokeBorder(tone.stroke(focused: focused), lineWidth: 2))
    }

    /// Main-panel row highlight with its standard horizontal inset.
    func panelRowHighlight(_ focused: Bool, shape: PanelRowShape = .capsule, tone: PanelRowTone = .normal) -> some View {
        panelHighlight(focused: focused, shape: shape, tone: tone)
            .padding(.horizontal, 8)
    }
}
