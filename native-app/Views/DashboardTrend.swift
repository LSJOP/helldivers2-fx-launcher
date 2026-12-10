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
    @Environment(\.interfaceTheme) private var interfaceTheme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let colors = TacticalColors(scheme: scheme, theme: interfaceTheme)
        let locale = Locale(identifier: language)
        let time = showsSeconds ? Date.FormatStyle().minute().second().locale(locale)
            : Date.FormatStyle().hour().minute().locale(locale)
        let number = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2)).locale(locale)
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                if points.isEmpty {
                    Text(NativeStrings.text("ui.dashboard.noData", language: language))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(colors.secondary.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
                        .transition(.opacity)
                } else {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(upperBound.formatted(number) + " " + unit)
                        Spacer(minLength: 0)
                        Text(verbatim: "0")
                    }
                    DashboardTrendPlot(points: points, window: window, upperBound: upperBound, dark: scheme == .dark,
                                       theme: interfaceTheme)
                        .equatable()
                        .overlay {
                            DashboardTrendHover(points: points, window: window, unit: unit,
                                                locale: locale, number: number, colors: colors)
                        }
                        .transition(.opacity)
                }
            }
            .frame(minHeight: 44, idealHeight: flexibleHeight ? 60 : 44, maxHeight: flexibleHeight ? .infinity : 44)
            HStack {
                Text(window.start.formatted(time))
                Spacer()
                Text(window.end.formatted(time))
            }
        }
        .font(.system(size: 9, weight: .medium)).monospacedDigit().foregroundStyle(colors.muted)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: points.isEmpty)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(points.last.map { $0.value.formatted(number) + " " + unit }
                            ?? NativeStrings.text("ui.dashboard.noData", language: language))
    }
}

// Keep pointer-driven updates out of the chart, axis labels and accessibility value.
private struct DashboardTrendHover: View {
    let points: [DashboardTrendPoint]
    let window: DateInterval
    let unit: String
    let locale: Locale
    let number: FloatingPointFormatStyle<Double>
    let colors: TacticalColors
    @State private var hover: Double?

    var body: some View {
        GeometryReader { geometry in
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hover = min(1, max(0, location.x / max(1, geometry.size.width)))
                    case .ended: hover = nil
                    }
                }
            if let hover,
               let point = nearbyPoint(to: window.start.addingTimeInterval(hover * window.duration)) {
                let x = geometry.size.width * point.at.timeIntervalSince(window.start) / window.duration
                Rectangle().fill(colors.muted.opacity(0.55))
                    .frame(width: 1).position(x: x, y: geometry.size.height / 2)
                    .allowsHitTesting(false)
                Text(point.at.formatted(.dateTime.hour().minute().second().locale(locale)) +
                     " · " + point.value.formatted(number) + " " + unit)
                    .padding(3).background(colors.dashboardCard, in: RoundedRectangle(cornerRadius: 4))
                    .position(x: min(max(64, x), max(64, geometry.size.width - 64)), y: 9)
                    .allowsHitTesting(false)
            }
        }
    }

    private func nearbyPoint(to date: Date) -> DashboardTrendPoint? {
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

    var body: some View {
        let colors = TacticalColors(scheme: dark ? .dark : .light, theme: theme)
        Canvas { context, size in
            var grid = Path()
            for fraction in [0.0, 0.5, 1.0] {
                grid.move(to: CGPoint(x: 0, y: size.height * fraction))
                grid.addLine(to: CGPoint(x: size.width, y: size.height * fraction))
            }
            context.stroke(grid, with: .color(colors.line.opacity(0.35)), lineWidth: 0.5)

            var line = Path()
            var fill = Path()
            var dots = Path()
            var previous: DashboardTrendPoint?
            var first: CGPoint?
            var last: CGPoint?
            func finish() {
                guard let first, let last else { return }
                if first == last {
                    dots.addEllipse(in: CGRect(x: first.x - 1.8, y: first.y - 1.8, width: 3.6, height: 3.6))
                } else {
                    fill.addLine(to: CGPoint(x: last.x, y: size.height))
                    fill.addLine(to: CGPoint(x: first.x, y: size.height))
                    fill.closeSubpath()
                }
            }
            for item in points {
                let point = CGPoint(x: 2 + max(0, size.width - 4) * item.at.timeIntervalSince(window.start) / window.duration,
                                    y: 2 + max(0, size.height - 4) * (1 - min(1, item.value / upperBound)))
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
                Gradient(colors: [colors.accent.opacity(0.29), colors.accent.opacity(0.02)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(colors.accent), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            context.fill(dots, with: .color(colors.accent))
        }
    }
}
