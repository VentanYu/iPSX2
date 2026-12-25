// PanelStyle.swift — Shared metrics, label style, and row tones for the in-game panel
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

enum PanelMetrics {
    /// Main panel rows all use this height so a capsule highlight has a stable radius.
    static let rowHeight: CGFloat = 44
    /// Half the main row height: used by the main capsule and the secondary rounded highlight.
    static let highlightRadius: CGFloat = rowHeight / 2
    static let iconSide: CGFloat = 22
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

extension View {
    /// Highlight fill/stroke without extra layout padding.
    @ViewBuilder
    func panelHighlight(focused: Bool, shape: PanelRowShape, tone: PanelRowTone = .normal) -> some View {
        switch shape {
        case .capsule:
            self
                .background(
                    Capsule().fill(tone.fill(focused: focused))
                )
                .overlay(
                    Capsule().strokeBorder(tone.stroke(focused: focused), lineWidth: 2)
                )
        case .rounded:
            let cornerRadius = PanelMetrics.highlightRadius
            self
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(tone.fill(focused: focused))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(tone.stroke(focused: focused), lineWidth: 2)
                )
        }
    }

    /// Main-panel row highlight with its standard horizontal inset.
    func panelRowHighlight(_ focused: Bool, shape: PanelRowShape = .capsule, tone: PanelRowTone = .normal) -> some View {
        panelHighlight(focused: focused, shape: shape, tone: tone)
            .padding(.horizontal, 8)
    }
}
