// PanelStyle.swift — Shared metrics, label style, and highlight shapes for the in-game panel
// SPDX-License-Identifier: GPL-3.0+

import SwiftUI

enum PanelMetrics {
    /// Main panel rows all use this height so a capsule highlight has a stable radius.
    static let rowHeight: CGFloat = 44
    /// Half the main row height: used by the main capsule and the secondary rounded highlight.
    static let highlightRadius: CGFloat = rowHeight / 2
    static let iconSide: CGFloat = 22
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
    func panelHighlight(focused: Bool, shape: PanelRowShape, destructive: Bool = false) -> some View {
        switch shape {
        case .capsule:
            self
                .background(
                    Capsule().fill(highlightFill(focused: focused, destructive: destructive))
                )
                .overlay(
                    Capsule().strokeBorder(highlightStroke(focused: focused, destructive: destructive), lineWidth: 2)
                )
        case .rounded:
            let cornerRadius = PanelMetrics.highlightRadius
            self
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(highlightFill(focused: focused, destructive: destructive))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(highlightStroke(focused: focused, destructive: destructive), lineWidth: 2)
                )
        }
    }

    /// Main-panel row highlight with its standard horizontal inset.
    func panelRowHighlight(_ focused: Bool, shape: PanelRowShape = .capsule, destructive: Bool = false) -> some View {
        panelHighlight(focused: focused, shape: shape, destructive: destructive)
            .padding(.horizontal, 8)
    }

    private func highlightFill(focused: Bool, destructive: Bool) -> Color {
        guard focused else { return .clear }
        let base = destructive ? Color.red : Color.accentColor
        return base.opacity(0.22)
    }

    private func highlightStroke(focused: Bool, destructive: Bool) -> Color {
        guard focused else { return .clear }
        return destructive ? .red : .accentColor
    }
}
