import SwiftUI
import Charts
import ColorEngine
import PrismaticaCore

// MARK: - Dashboard

struct DashboardTemplate: View {
    let theme: ResolvedTheme

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6).fill(theme[.primary]).frame(width: 22, height: 22)
                        .overlay(Image(systemName: "sparkles").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.onPrimary.swiftUIColor))
                    Text("Northwind").font(.system(size: 15, weight: .bold))
                }
                .padding(.bottom, 14)
                ForEach(Array(["Overview", "Customers", "Revenue", "Reports", "Settings"].enumerated()), id: \.offset) { i, item in
                    HStack(spacing: 8) {
                        Image(systemName: ["square.grid.2x2", "person.2", "chart.line.uptrend.xyaxis", "doc.text", "gearshape"][i])
                            .frame(width: 18)
                        Text(item)
                        Spacer()
                    }
                    .font(.system(size: 13, weight: i == 0 ? .semibold : .regular))
                    .foregroundStyle(i == 0 ? theme.readable(.primary, on: .surface) : theme[.mutedText])
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 8).fill(i == 0 ? theme[.primary].opacity(0.12) : .clear))
                }
                Spacer()
            }
            .padding(18)
            .frame(width: 200)
            .background(theme[.surface])
            .overlay(alignment: .trailing) { Rectangle().fill(theme[.border]).frame(width: 1) }

            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Overview").font(.system(size: 24, weight: .bold)).foregroundStyle(theme[.text])
                        Text("Last 30 days").font(.system(size: 13)).foregroundStyle(theme[.mutedText])
                    }
                    Spacer()
                    Text("Export")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme[.text])
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme[.border], lineWidth: 1))
                    Text("New Report")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.onPrimary.swiftUIColor)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(theme[.primary]))
                }
                HStack(spacing: 14) {
                    KPI(theme: theme, title: "Revenue", value: "$84.2k", delta: "+12.4%", role: .success, symbol: "arrow.up.right")
                    KPI(theme: theme, title: "Active users", value: "12,480", delta: "+3.1%", role: .success, symbol: "arrow.up.right")
                    KPI(theme: theme, title: "Churn", value: "2.8%", delta: "+0.6%", role: .destructive, symbol: "arrow.up.right")
                    KPI(theme: theme, title: "Tickets", value: "137", delta: "Needs review", role: .warning, symbol: "exclamationmark.triangle")
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Revenue by channel").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme[.text])
                    SeriesChart(theme: theme, compact: true)
                        .frame(height: 170)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme[.surface]))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme[.border], lineWidth: 1))
                VStack(spacing: 0) {
                    ForEach(Array([("Acme Co.", "Paid", ThemeRole.success, "checkmark.circle.fill"),
                                   ("Globex", "Pending", .warning, "clock.fill"),
                                   ("Initech", "Overdue", .destructive, "exclamationmark.octagon.fill"),
                                   ("Umbrella", "Draft", .info, "pencil.circle.fill")].enumerated()), id: \.offset) { i, row in
                        HStack {
                            Text(row.0).foregroundStyle(theme[.text])
                            Spacer()
                            Text("$\(1_200 + i * 740)").foregroundStyle(theme[.mutedText]).monospacedDigit()
                            StatusPill(theme: theme, text: row.1, role: row.2, symbol: row.3).frame(width: 110, alignment: .trailing)
                        }
                        .font(.system(size: 13))
                        .padding(.vertical, 10).padding(.horizontal, 14)
                        if i < 3 { Rectangle().fill(theme[.border]).frame(height: 1) }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(theme[.surface]))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme[.border], lineWidth: 1))
            }
            .padding(24)
        }
        .frame(width: 1060, height: 700)
        .background(theme[.background])
    }
}

private struct KPI: View {
    let theme: ResolvedTheme
    let title: String
    let value: String
    let delta: String
    let role: ThemeRole
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundStyle(theme[.mutedText])
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(theme[.text])
            Label(delta, systemImage: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(readable(role))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(theme[.surface]))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme[.border], lineWidth: 1))
    }

    /// Status text is nudged to 4.5:1 against the surface so it stays readable.
    private func readable(_ role: ThemeRole) -> Color {
        let c = theme.value(role)
        let surface = theme.value(.surface)
        return (Contrast.nearestCompliant(adjusting: c, against: surface, targetRatio: 4.5, space: .displayP3)?.color ?? c).swiftUIColor
    }
}

struct StatusPill: View {
    let theme: ResolvedTheme
    let text: String
    let role: ThemeRole
    let symbol: String

    var body: some View {
        let fill = theme.value(role)
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Contrast.bestForeground(on: fill).swiftUIColor)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Capsule().fill(fill.swiftUIColor))
    }
}

// MARK: - Marketing

struct MarketingTemplate: View {
    let theme: ResolvedTheme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Lumen").font(.system(size: 18, weight: .heavy)).foregroundStyle(theme[.text])
                Spacer()
                ForEach(["Product", "Pricing", "Customers", "Docs"], id: \.self) {
                    Text($0).font(.system(size: 13)).foregroundStyle(theme[.mutedText]).padding(.horizontal, 10)
                }
                Text("Sign in").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.readable(.primary, on: .background)).padding(.leading, 10)
            }
            .padding(.horizontal, 48).padding(.vertical, 20)

            VStack(spacing: 18) {
                Text("NEW · VERSION 3")
                    .font(.system(size: 11, weight: .bold)).kerning(1.2)
                    .foregroundStyle(theme.onAccent.swiftUIColor)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(theme[.accent]))
                Text("Design with color\nthat means something.")
                    .font(.system(size: 52, weight: .bold, design: .serif))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme[.text])
                Text("Build palettes, test them against real interfaces and ship tokens your whole team can trust.")
                    .font(.system(size: 18)).foregroundStyle(theme[.mutedText]).multilineTextAlignment(.center).frame(maxWidth: 560)
                HStack(spacing: 12) {
                    Text("Start free trial").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.onPrimary.swiftUIColor)
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .background(Capsule().fill(theme[.primary]))
                    Text("Watch demo  ▶").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme[.text])
                        .padding(.horizontal, 22).padding(.vertical, 12)
                        .overlay(Capsule().strokeBorder(theme[.border], lineWidth: 1.5))
                }
            }
            .padding(.vertical, 48)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: [theme[.background], theme[.surface]], startPoint: .top, endPoint: .bottom)
            )

            HStack(alignment: .top, spacing: 18) {
                ForEach(Array([("paintpalette", "Perceptual engine", ThemeRole.primary),
                               ("checkmark.shield", "Accessible by default", .secondary),
                               ("arrow.triangle.branch", "Tokens everywhere", .accent)].enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: f.0)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Contrast.bestForeground(on: theme.value(f.2)).swiftUIColor)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 10).fill(theme[f.2]))
                        Text(f.1).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme[.text])
                        Text("Every color decision is measured in OKLCH and checked against WCAG before it ships.")
                            .font(.system(size: 13)).foregroundStyle(theme[.mutedText])
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16).fill(theme[.surface]))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme[.border], lineWidth: 1))
                }
            }
            .padding(.horizontal, 48).padding(.vertical, 32)

            HStack {
                Text("“We cut our color review cycle from a week to an afternoon.”")
                    .font(.system(size: 20, weight: .medium, design: .serif)).italic()
                    .foregroundStyle(theme[.text])
                Spacer()
                Text("— Priya N., Design Lead").font(.system(size: 13)).foregroundStyle(theme[.mutedText])
            }
            .padding(28)
            .overlay(alignment: .leading) { Rectangle().fill(theme[.accent]).frame(width: 4) }
            .padding(.horizontal, 48).padding(.bottom, 36)
        }
        .frame(width: 1060)
        .background(theme[.background])
    }
}

// MARK: - Editorial

struct EditorialTemplate: View {
    let theme: ResolvedTheme

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(alignment: .leading, spacing: 16) {
                Text("DESIGN · ESSAY").font(.system(size: 12, weight: .bold)).kerning(2).foregroundStyle(accentText)
                Text("The Quiet Mathematics of a Good Palette")
                    .font(.system(size: 44, weight: .bold, design: .serif))
                    .foregroundStyle(theme[.text])
                    .fixedSize(horizontal: false, vertical: true)
                Text("By Mara Lindqvist · 8 min read").font(.system(size: 13)).foregroundStyle(theme[.mutedText])
                Rectangle().fill(theme[.border]).frame(height: 1)
                HStack(alignment: .top, spacing: 6) {
                    Text("C").font(.system(size: 64, weight: .bold, design: .serif)).foregroundStyle(accentText)
                        .padding(.top, -10)
                    Text("olor feels like instinct, but the palettes that last are usually built on measurable relationships: lightness that steps evenly, chroma that is spent deliberately, and hue that holds together under pressure.")
                        .font(.system(size: 17, design: .serif)).foregroundStyle(theme[.text]).lineSpacing(5)
                }
                Text("When a designer says a palette “feels balanced”, they are often describing contrast between the darkest and lightest tones, and a single accent carrying most of the saturation. Everything else recedes.")
                    .font(.system(size: 17, design: .serif)).foregroundStyle(theme[.text]).lineSpacing(5)
                Text("“Spend chroma like money.”")
                    .font(.system(size: 26, weight: .semibold, design: .serif)).italic()
                    .foregroundStyle(theme[.text])
                    .padding(.leading, 18)
                    .overlay(alignment: .leading) { Rectangle().fill(theme[.accent]).frame(width: 4) }
                    .padding(.vertical, 8)
                Text("Read next: Why OKLCH beats HSL for design systems →")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(linkText).underline()
            }
            .frame(width: 580)
            VStack(alignment: .leading, spacing: 10) {
                LinearGradient(colors: theme.palette.map(\.swiftUIColor), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: 300, height: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text("Fig. 1 — The palette interpolated in OKLCH.").font(.system(size: 12, design: .serif)).italic().foregroundStyle(theme[.mutedText])
                Rectangle().fill(theme[.border]).frame(height: 1).padding(.vertical, 8)
                Text("IN THIS ISSUE").font(.system(size: 11, weight: .bold)).kerning(1.6).foregroundStyle(theme[.mutedText])
                ForEach(["Type on tinted paper", "A field guide to grays", "Contrast that survives sunlight"], id: \.self) {
                    Text($0).font(.system(size: 15, weight: .medium, design: .serif)).foregroundStyle(theme[.text])
                }
            }
        }
        .padding(48)
        .frame(width: 1060, alignment: .topLeading)
        .background(theme[.background])
    }

    private var accentText: Color {
        let c = theme.value(.accent)
        return (Contrast.nearestCompliant(adjusting: c, against: theme.value(.background), targetRatio: 3, space: .displayP3)?.color ?? c).swiftUIColor
    }

    private var linkText: Color {
        let c = theme.value(.primary)
        return (Contrast.nearestCompliant(adjusting: c, against: theme.value(.background), targetRatio: 4.5, space: .displayP3)?.color ?? c).swiftUIColor
    }
}

// MARK: - Chart

struct ChartPoint: Identifiable {
    let id = UUID()
    let series: String
    let month: Int
    let value: Double
}

/// Multi-series chart that never relies on hue alone: every series has its
/// own symbol shape, line dash and end label.
struct SeriesChart: View {
    let theme: ResolvedTheme
    var compact = false

    private var seriesColors: [ColorValue] {
        let bg = theme.value(.background)
        let candidates = theme.palette.filter { Contrast.ratio($0, bg) >= 1.8 }
        let base = candidates.isEmpty ? [theme.value(.primary), theme.value(.accent), theme.value(.secondary)] : candidates
        return Array(base.prefix(compact ? 3 : 5))
    }

    private var data: [ChartPoint] {
        let names = ["Direct", "Search", "Social", "Email", "Partners"]
        return seriesColors.indices.flatMap { s in
            (1...8).map { m in
                ChartPoint(series: names[s], month: m, value: 20 + Double(s) * 9 + sin(Double(m + s * 2) / 1.6) * 8 + Double(m) * (2.5 - Double(s) * 0.4))
            }
        }
    }

    var body: some View {
        let names = Array(["Direct", "Search", "Social", "Email", "Partners"].prefix(seriesColors.count))
        let shapes: [BasicChartSymbolShape] = [.circle, .square, .triangle, .diamond, .pentagon]
        Chart(data) { point in
            LineMark(x: .value("Month", point.month), y: .value("Value", point.value))
                .foregroundStyle(by: .value("Series", point.series))
                .symbol(by: .value("Series", point.series))
                .lineStyle(by: .value("Series", point.series))
                .interpolationMethod(.catmullRom)
            if point.month == 8 {
                PointMark(x: .value("Month", point.month), y: .value("Value", point.value))
                    .opacity(0)
                    .annotation(position: .trailing, spacing: 6) {
                        Text(point.series).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme[.text])
                    }
            }
        }
        .chartForegroundStyleScale(domain: names, range: seriesColors.map(\.swiftUIColor))
        .chartSymbolScale(domain: names, range: Array(shapes.prefix(names.count)))
        .chartLineStyleScale(domain: names, range: [StrokeStyle(lineWidth: 2.5), StrokeStyle(lineWidth: 2.5, dash: [6, 3]),
                                                     StrokeStyle(lineWidth: 2.5, dash: [2, 3]), StrokeStyle(lineWidth: 2.5, dash: [8, 3, 2, 3]),
                                                     StrokeStyle(lineWidth: 2.5, dash: [1, 2])].prefix(names.count).map { $0 })
        .chartXAxis {
            AxisMarks(values: Array(1...8)) { value in
                AxisGridLine().foregroundStyle(theme[.border])
                AxisValueLabel {
                    if let m = value.as(Int.self) {
                        Text(["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug"][m - 1]).foregroundStyle(theme[.mutedText])
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine().foregroundStyle(theme[.border])
                AxisValueLabel().foregroundStyle(theme[.mutedText])
            }
        }
        .chartLegend(compact ? .hidden : .visible)
        .chartPlotStyle { $0.padding(.trailing, 50) }
    }
}

struct ChartTemplate: View {
    let theme: ResolvedTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Acquisition by channel").font(.system(size: 22, weight: .bold)).foregroundStyle(theme[.text])
            Text("Series are distinguished by color, symbol, line pattern and direct labels.")
                .font(.system(size: 13)).foregroundStyle(theme[.mutedText])
            SeriesChart(theme: theme)
                .frame(height: 320)
            HStack(alignment: .bottom, spacing: 22) {
                ForEach(Array(theme.palette.prefix(6).enumerated()), id: \.offset) { i, c in
                    VStack(spacing: 6) {
                        Text("\(30 + (i * 17) % 55)%").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme[.text])
                        RoundedRectangle(cornerRadius: 6)
                            .fill(c.swiftUIColor)
                            .overlay(BarPattern(index: i).foregroundStyle(Contrast.bestForeground(on: c).swiftUIColor.opacity(0.35)))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme[.border], lineWidth: 1))
                            .frame(width: 56, height: CGFloat(60 + (i * 37) % 120))
                        Text("Q\(i % 4 + 1) · \(["NA", "EU", "APAC", "LATAM", "MEA", "ANZ"][i])").font(.system(size: 11)).foregroundStyle(theme[.mutedText])
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(36)
        .frame(width: 900)
        .background(theme[.background])
    }
}

/// Distinct fill patterns so bars are identifiable without color.
private struct BarPattern: View {
    let index: Int

    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 7
            var path = Path()
            switch index % 4 {
            case 0: return
            case 1:
                var x: CGFloat = -size.height
                while x < size.width { path.move(to: CGPoint(x: x, y: size.height)); path.addLine(to: CGPoint(x: x + size.height, y: 0)); x += spacing }
            case 2:
                var y: CGFloat = 0
                while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += spacing }
            default:
                var y: CGFloat = 3
                while y < size.height {
                    var x: CGFloat = 3
                    while x < size.width { path.addEllipse(in: CGRect(x: x, y: y, width: 2.4, height: 2.4)); x += spacing }
                    y += spacing
                }
            }
            context.stroke(path, with: .foreground, lineWidth: 1.2)
            context.fill(path, with: .foreground)
        }
    }
}

// MARK: - Mobile

struct MobileTemplate: View {
    let theme: ResolvedTheme
    @State private var toggleOn = true

    var body: some View {
        HStack(spacing: 40) {
            phone
            VStack(alignment: .leading, spacing: 14) {
                Text("Card surfaces").font(.system(size: 20, weight: .bold)).foregroundStyle(theme[.text])
                Text("Primary actions use the primary role with an automatically chosen label color. Status appears with icons and text, never color alone.")
                    .font(.system(size: 13)).foregroundStyle(theme[.mutedText]).frame(width: 300, alignment: .leading)
                StatusPill(theme: theme, text: "Delivered", role: .success, symbol: "checkmark.circle.fill")
                StatusPill(theme: theme, text: "Delayed", role: .warning, symbol: "clock.badge.exclamationmark")
                StatusPill(theme: theme, text: "Failed", role: .destructive, symbol: "xmark.octagon.fill")
                StatusPill(theme: theme, text: "In transit", role: .info, symbol: "shippingbox.fill")
            }
        }
        .padding(40)
        .frame(width: 900)
        .background(theme[.surface])
    }

    private var phone: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("9:41").font(.system(size: 13, weight: .semibold))
                Spacer()
                Image(systemName: "wifi"); Image(systemName: "battery.100")
            }
            .foregroundStyle(theme[.text])
            Text("Good morning").font(.system(size: 13)).foregroundStyle(theme[.mutedText])
            Text("Your plants").font(.system(size: 28, weight: .bold)).foregroundStyle(theme[.text])
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Circle().fill(theme[.accent]).frame(width: 40, height: 40)
                        .overlay(Image(systemName: "leaf.fill").foregroundStyle(theme.onAccent.swiftUIColor))
                    VStack(alignment: .leading) {
                        Text("Monstera").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme[.text])
                        Text("Water in 2 days").font(.system(size: 12)).foregroundStyle(theme[.mutedText])
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(theme[.mutedText])
                }
                ProgressView(value: 0.68).tint(theme[.primary])
                Toggle("Reminders", isOn: $toggleOn).tint(theme[.primary]).foregroundStyle(theme[.text]).font(.system(size: 14))
                Text("Water now")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.onPrimary.swiftUIColor)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme[.primary]))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 20).fill(theme[.surface]))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(theme[.border], lineWidth: 1))
            HStack {
                Label("Low light", systemImage: "sun.min").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme[.text])
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(theme[.secondary].opacity(0.25)))
                Label("Pet safe", systemImage: "pawprint").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme[.text])
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(theme[.accent].opacity(0.25)))
            }
            Spacer()
            HStack {
                ForEach(["house.fill", "magnifyingglass", "calendar", "person"], id: \.self) { s in
                    Image(systemName: s).font(.system(size: 18))
                        .foregroundStyle(s == "house.fill" ? theme.readable(.primary, on: .background, ratio: 3) : theme[.mutedText])
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 10)
            .overlay(alignment: .top) { Rectangle().fill(theme[.border]).frame(height: 1) }
        }
        .padding(20)
        .frame(width: 320, height: 620)
        .background(theme[.background])
        .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 44, style: .continuous).strokeBorder(Color.black.opacity(0.85), lineWidth: 8))
    }
}

// MARK: - Tokens

struct TokenSpecimenTemplate: View {
    let theme: ResolvedTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Design tokens").font(.system(size: 22, weight: .bold))
                Spacer()
                Text("Contrast vs background / text").font(.system(size: 12)).foregroundStyle(theme[.mutedText])
            }
            .foregroundStyle(theme[.text])
            .padding(24)
            ForEach(ThemeRole.allCases) { role in
                let c = theme.value(role)
                HStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 8).fill(c.swiftUIColor).frame(width: 64, height: 40)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme[.border], lineWidth: 1))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("--color-\(role.semanticRole.tokenName)").font(.system(size: 13, weight: .semibold, design: .monospaced))
                        Text(role.title).font(.system(size: 12)).foregroundStyle(theme[.mutedText])
                    }
                    .frame(width: 220, alignment: .leading)
                    Text(c.hex).font(.system(size: 13, design: .monospaced)).frame(width: 90, alignment: .leading)
                    Text(ColorFormatter.oklchCSS(c)).font(.system(size: 12, design: .monospaced)).foregroundStyle(theme[.mutedText])
                        .frame(width: 230, alignment: .leading)
                    Spacer()
                    Text(String(format: "%.2f", Contrast.ratio(c, theme.value(.background)))).monospacedDigit()
                    Text(String(format: "%.2f", Contrast.ratio(c, theme.value(.text)))).monospacedDigit().foregroundStyle(theme[.mutedText])
                }
                .font(.system(size: 13))
                .foregroundStyle(theme[.text])
                .padding(.horizontal, 24).padding(.vertical, 10)
                .overlay(alignment: .top) { Rectangle().fill(theme[.border]).frame(height: 1) }
            }
        }
        .frame(width: 960)
        .background(theme[.background])
    }
}
