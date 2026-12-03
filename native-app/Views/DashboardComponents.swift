import SwiftUI

struct DashboardSurface: ViewModifier {
    static let detailHeight: CGFloat = 272
    let minimumHeight: CGFloat
    var inset: CGFloat = 13
    var selected = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let colors = TacticalColors(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: TacticalControlMetrics.cardRadius + 3)
        content
            .padding(inset)
            .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
            .background(colors.dashboardCard, in: shape)
            .overlay {
                shape.strokeBorder(selected ? colors.yellow : .clear, lineWidth: 1.5)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selected)
                    .allowsHitTesting(false)
            }
    }
}

struct DashboardCardTitle: View {
    let title: String
    let symbol: String
    var summary = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = TacticalColors(scheme: scheme)
        Label {
            Text(title).lineLimit(summary ? 2 : nil)
                .accessibilityAddTraits(summary ? [] : .isHeader)
        } icon: {
            Image(systemName: symbol).foregroundStyle(colors.accent)
                .font(.system(size: summary ? 13 : 16, weight: .semibold))
                .accessibilityHidden(true)
        }
        .font(summary ? TacticalTypography.caption.weight(.semibold) : TacticalTypography.module)
    }
}

struct DashboardStatusPill: View {
    let title: String
    let level: HostMemoryLevel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let color = level.color(TacticalColors(scheme: scheme))
        HStack(spacing: 4) {
            DashboardMetricLight(level: level).scaleEffect(0.72)
            Text(title).font(TacticalTypography.caption.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 6).padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.12), in: Capsule())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: level)
        .accessibilityElement(children: .combine)
    }
}

struct DashboardValue: View {
    let number: String?
    let unit: String
    let fallback: String
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if let number {
                Text(number).font(.system(size: size, weight: .bold)).monospacedDigit()
                Text(verbatim: unit).font(TacticalTypography.caption.weight(.semibold))
            } else {
                Text(fallback).font(TacticalTypography.caption.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .accessibilityElement(children: .combine)
    }
}

struct DashboardDivider: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(TacticalColors(scheme: scheme).line.opacity(0.42))
            .frame(height: 1).accessibilityHidden(true)
    }
}

struct DashboardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Interaction(label: configuration.label, pressed: configuration.isPressed)
    }

    private struct Interaction<Label: View>: View {
        let label: Label
        let pressed: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            label
                .opacity(pressed ? 0.76 : enabled && hovered ? 0.91 : 1)
                .onHover { hovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        }
    }
}

extension DashboardStatus {
    var level: HostMemoryLevel {
        switch tone {
        case .success: .normal
        case .working, .pending: .warning
        case .failed: .critical
        case .unknown: .unknown
        }
    }
}
