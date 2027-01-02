import SwiftUI

struct DashboardTrendPoint: Equatable {
    let at: Date
    let value: Double
    let series: Int
    let index: Int
}

struct DashboardTrend: View {
    let points: [DashboardTrendPoint]
    let window: DateInterval
    let upperBound: Double
    let unit: String
    let title: String
    let language: String
    var showsSeconds = false
    var flexibleHeight = false
    var networkEmptyText: String? = nil
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let locale = Locale(identifier: language)
        let time = showsSeconds ? Date.FormatStyle().hour().minute().second().locale(locale)
            : Date.FormatStyle().hour().minute().locale(locale)
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).locale(locale)
        let network = networkEmptyText != nil
        let emptyText = networkEmptyText ?? NativeStrings.text("ui.dashboard.noData", language: language)
        let axis = HStack {
            Text(window.start.formatted(time))
            Spacer()
            if network {
                Text(window.start.addingTimeInterval(window.duration / 2).formatted(time))
                Spacer()
            }
            Text(window.end.formatted(time))
        }
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                if points.isEmpty {
                    Text(emptyText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(colors.secondary.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        .transition(.opacity)
                } else {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(upperBound.formatted(number) + " " + unit)
                        Spacer(minLength: 0)
                        if network {
                            Text((upperBound / 2).formatted(number))
                            Spacer(minLength: 0)
                        }
                        Text(verbatim: "0")
                    }
                    .padding(.bottom, network ? 15 : 0)
                    VStack(spacing: 1) {
                        DashboardTrendPlot(points: points, window: window, upperBound: upperBound, dark: scheme == .dark,
                                           theme: interfaceTheme, network: network)
                            .equatable()
                            .overlay {
                                DashboardTrendHover(points: points, window: window, unit: unit, locale: locale,
                                                    number: number, colors: colors, networkCeiling: network ? upperBound : nil)
                            }
                            .transition(.opacity)
                        if network { axis.frame(height: 14) }
                    }
                }
            }
            .frame(minHeight: network ? 75 : 44, idealHeight: network ? 88 : (flexibleHeight ? 60 : 44),
                   maxHeight: network ? (flexibleHeight ? 105 : 88) : (flexibleHeight ? .infinity : 44))
            if !network { axis }
        }
        .font(.system(size: network ? 10 : 9, weight: .medium)).monospacedDigit()
        .foregroundStyle(network ? colors.text.opacity(0.84) : colors.muted)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: points.isEmpty)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(points.last.map { $0.value.formatted(number) + " " + unit }
                            ?? emptyText)
    }
}

// Drawing and pointer hit testing share exactly the same inset and scale.
private func networkPlotBounds(_ size: CGSize) -> CGRect {
    CGRect(x: 4, y: 6, width: max(1, size.width - 8), height: max(1, size.height - 12))
}

// Keep pointer-driven updates out of the chart, axis labels and accessibility value.
private struct DashboardTrendHover: View {
    let points: [DashboardTrendPoint]
    let window: DateInterval
    let unit: String
    let locale: Locale
    let number: FloatingPointFormatStyle<Double>
    let colors: TacticalColors
    let networkCeiling: Double?
    @State private var hover: Double?

    var body: some View {
        GeometryReader { geometry in
            let bounds = networkCeiling == nil ? CGRect(origin: .zero, size: geometry.size) : networkPlotBounds(geometry.size)
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hover = min(1, max(0, (location.x - bounds.minX) / max(1, bounds.width)))
                    case .ended: hover = nil
                    }
                }
            if let hover,
               let point = nearbyPoint(to: window.start.addingTimeInterval(hover * window.duration), width: bounds.width) {
                let x = bounds.minX + bounds.width * point.at.timeIntervalSince(window.start) / window.duration
                Rectangle().fill(colors.muted.opacity(0.55))
                    .frame(width: 1).position(x: x, y: geometry.size.height / 2)
                    .allowsHitTesting(false)
                let label = Text(point.at.formatted(.dateTime.hour().minute().second().locale(locale)) +
                                 " · " + point.value.formatted(number) + " " + unit)
                    .padding(3).background(colors.dashboardCard, in: RoundedRectangle(cornerRadius: 4))
                    .allowsHitTesting(false)
                if let networkCeiling {
                    let y = bounds.maxY - bounds.height * min(1, point.value / networkCeiling)
                    Circle().fill(colors.dashboardCard)
                        .overlay { Circle().stroke(colors.accent, lineWidth: 1.5) }
                        .frame(width: 6, height: 6)
                        .position(x: x, y: y)
                        .allowsHitTesting(false)
                    label.foregroundStyle(colors.text)
                        .frame(maxWidth: .infinity, alignment: x < bounds.midX ? .trailing : .leading)
                } else {
                    label.position(x: min(max(64, x), max(64, geometry.size.width - 64)), y: 9)
                }
            }
        }
    }

    private func nearbyPoint(to date: Date, width: CGFloat) -> DashboardTrendPoint? {
        if networkCeiling != nil {
            // Samples are chronological. Snap to an actual observation on a
            // connected segment, or only within the dot's reach across a gap.
            var low = 0, high = points.count
            while low < high {
                let mid = (low + high) / 2
                if points[mid].at < date { low = mid + 1 } else { high = mid }
            }
            let left = low > 0 ? points[low - 1] : nil
            let right = low < points.count ? points[low] : nil
            let nearest: DashboardTrendPoint?
            if let left, let right {
                nearest = date.timeIntervalSince(left.at) < right.at.timeIntervalSince(date) ? left : right
                if left.series == right.series, right.index == left.index + 1 { return nearest }
            } else {
                nearest = left ?? right
            }
            guard let nearest, abs(nearest.at.timeIntervalSince(date)) <= window.duration * 4 / Double(width) else { return nil }
            return nearest
        }
        let nearest = points.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
        guard let nearest, abs(nearest.at.timeIntervalSince(date)) <= max(5, window.duration / 36) else { return nil }
        return nearest
    }
}

private struct DashboardTrendPlot: View, Equatable {
    let points: [DashboardTrendPoint]
    let window: DateInterval
    let upperBound: Double
    let dark: Bool
    let theme: InterfaceTheme
    let network: Bool

    var body: some View {
        let colors = TacticalColors(scheme: dark ? .dark : .light, theme: theme)
        Canvas { context, size in
            let bounds = network ? networkPlotBounds(size) : CGRect(origin: .zero, size: size)
            let plot = network ? bounds : bounds.insetBy(dx: 2, dy: 2)
            var grid = Path()
            for fraction in [0.0, 0.5, 1.0] {
                let y = bounds.minY + bounds.height * fraction
                grid.move(to: CGPoint(x: bounds.minX, y: y))
                grid.addLine(to: CGPoint(x: bounds.maxX, y: y))
            }
            let gridColor = network ? colors.muted.opacity(0.26) : colors.line.opacity(0.35)
            context.stroke(grid, with: .color(gridColor), lineWidth: network ? 0.75 : 0.5)

            var line = Path()
            var fill = Path()
            var dots = Path()
            var previous: DashboardTrendPoint?
            var first: CGPoint?
            var last: CGPoint?
            func finish() {
                guard let first, let last else { return }
                if first == last {
                    let radius: CGFloat = network ? 2.6 : 1.8
                    dots.addEllipse(in: CGRect(x: first.x - radius, y: first.y - radius, width: 2 * radius, height: 2 * radius))
                } else {
                    fill.addLine(to: CGPoint(x: last.x, y: bounds.maxY))
                    fill.addLine(to: CGPoint(x: first.x, y: bounds.maxY))
                    fill.closeSubpath()
                }
            }
            for item in points {
                let point = CGPoint(x: plot.minX + plot.width * item.at.timeIntervalSince(window.start) / window.duration,
                                    y: plot.maxY - plot.height * min(1, item.value / upperBound))
                if let previous, previous.series == item.series, previous.index + 1 == item.index {
                    line.addLine(to: point)
                    fill.addLine(to: point)
                } else {
                    finish()
                    first = point
                    line.move(to: point)
                    fill.move(to: point)
                }
                previous = item
                last = point
            }
            finish()
            context.fill(fill, with: .linearGradient(
                Gradient(colors: [colors.accent.opacity(network ? (dark ? 0.37 : 0.26) : 0.29),
                                  colors.accent.opacity(network ? 0.045 : 0.02)]),
                startPoint: CGPoint(x: 0, y: bounds.minY), endPoint: CGPoint(x: 0, y: bounds.maxY)))
            context.stroke(line, with: .color(colors.accent),
                           style: StrokeStyle(lineWidth: network ? 2 : 1.5, lineCap: .round, lineJoin: .round))
            context.fill(dots, with: .color(colors.accent))
        }
    }
}
