import SwiftUI
import Charts

struct ChartPoint: Identifiable, Hashable {
    var id: String
    var date: Date
    var value: Double
    var sample: Bool
}

/// Line chart with an area fill. Logged points are filled, sample points are hollow.
struct StatsLineChart: View {
    @Environment(\.theme) private var theme
    var points: [ChartPoint]
    var unit: String
    var label: String

    var body: some View {
        if points.isEmpty {
            Text("No entries yet.").foregroundStyle(theme.muted).frame(maxWidth: .infinity, minHeight: 160)
        } else {
            let values = points.map(\.value)
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let pad = max(1, (hi - lo) * 0.15)
            let domain = (lo - pad)...(hi + pad)
            Chart {
                ForEach(points) { point in
                    AreaMark(x: .value("Date", point.date), yStart: .value("Base", domain.lowerBound), yEnd: .value(unit, point.value))
                        .foregroundStyle(LinearGradient(colors: [theme.accent.opacity(0.35), theme.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.linear)
                    LineMark(x: .value("Date", point.date), y: .value(unit, point.value))
                        .foregroundStyle(theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    PointMark(x: .value("Date", point.date), y: .value(unit, point.value))
                        .symbol {
                            if point.sample {
                                Circle().strokeBorder(theme.accent, lineWidth: 2).background(Circle().fill(theme.card)).frame(width: 10, height: 10)
                            } else {
                                Circle().fill(theme.accent).frame(width: 10, height: 10)
                            }
                        }
                }
            }
            .chartYScale(domain: domain)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(theme.muted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(theme.line)
                    AxisValueLabel().foregroundStyle(theme.muted)
                }
            }
            .frame(height: 190)
            .accessibilityLabel(label)
        }
    }
}

struct ChartLegend: View {
    @Environment(\.theme) private var theme
    var hasSample: Bool
    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) { Circle().fill(theme.accent).frame(width: 9, height: 9); Text("Logged") }
            if hasSample { HStack(spacing: 6) { Circle().strokeBorder(theme.accent, lineWidth: 2).frame(width: 9, height: 9); Text("Sample") } }
        }
        .font(.system(size: 13))
        .foregroundStyle(theme.muted)
    }
}

struct StatsSections: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            BodyStatsCard()
            if store.state.weightLog.contains(where: { $0.sample == true }) || store.state.liftLog.contains(where: { $0.sample == true }) {
                SampleNotice()
            }
            WeightSection().id("weight")
            StrengthSection().id("strength")
        }
        .onAppear { store.seedStats() }
    }
}

struct BodyStatsCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var editing = false
    @State private var form = BodyStats.Form()

    var body: some View {
        let p = store.state.profile
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Kicker("Body stats")
                Spacer()
                SegmentedPills(options: [(Units.imperial, "ft · lb"), (Units.metric, "cm · kg")],
                               selection: Binding(get: { p.units }, set: { store.setUnits($0) }), mini: true)
                    .frame(width: 160)
            }
            if editing {
                BodyStatsFields(form: $form)
                HStack {
                    Button("Cancel") { editing = false }.buttonStyle(.ghost)
                    Spacer()
                    Button("Save stats") {
                        guard case let .ok(heightCm, weightKg) = BodyStats.parse(form), let gender = form.gender else {
                            store.notify("Check the highlighted fields.")
                            return
                        }
                        store.setBody(gender: gender, units: form.units, heightCm: heightCm, weightKg: weightKg)
                        editing = false
                        store.notify("Stats saved.")
                    }
                    .buttonStyle(.primary)
                    .disabled(!BodyStats.parse(form).isOK || form.gender == nil)
                }
            } else {
                HStack {
                    StatTile(value: p.bodyStatsSet ? p.gender.label : "—", label: "Gender")
                    StatTile(value: p.bodyStatsSet ? BodyStats.formatHeight(p.heightCm, p.units) : "—", label: "Height")
                    StatTile(value: p.bodyStatsSet ? BodyStats.formatWeight(p.weightKg, p.units) : "—", label: "Weight")
                }
                if !p.bodyStatsSet { Fine("Not set yet. Add height, weight, and gender to start the weight log and tighten the calorie estimate.") }
                Button(p.bodyStatsSet ? "Edit stats" : "Add your stats") {
                    form = BodyStats.form(from: p)
                    if !p.bodyStatsSet { form.units = p.units }
                    editing = true
                }
                .buttonStyle(.ghostFull)
            }
        }
        .card()
    }
}

struct SampleNotice: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sample history").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
            Text("The charts start with a few weeks of made-up sample history so they aren’t empty. Sample rows are tagged and drawn as hollow points.")
                .font(.system(size: 14)).foregroundStyle(theme.muted)
            Button("Clear sample data") {
                store.clearSampleStats()
                store.notify("Sample data cleared.")
            }
            .buttonStyle(.ghostSmall)
            .accessibilityIdentifier("clearSample")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(theme.card.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(theme.muted.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }
}

struct WeightSection: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var date = Date()
    @State private var value = ""
    @State private var showAll = false

    var body: some View {
        let units = store.state.profile.units
        let unit = BodyStats.weightUnit(units)
        let rows = BodyStats.weightRows(store.state.weightLog)
        let desc = Array(rows.reversed())
        let shown = showAll ? desc : Array(desc.prefix(6))
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Body weight", trailing: "\(rows.count) entries")
            VStack(alignment: .leading, spacing: 10) {
                StatsLineChart(points: rows.map { ChartPoint(id: $0.id, date: BodyStats.date($0.entry.date), value: BodyStats.weightValue($0.entry.kg, units), sample: $0.entry.sample == true) },
                               unit: unit, label: "Body weight over time in \(unit)")
                ChartLegend(hasSample: rows.contains { $0.entry.sample == true })
                if let first = rows.first, let last = rows.last, rows.count > 1 {
                    let delta = BodyStats.weightValue(last.entry.kg, units) - BodyStats.weightValue(first.entry.kg, units)
                    Text("Latest **\(Logic.trimNumber(BodyStats.weightValue(last.entry.kg, units))) \(unit)** · \(signed(delta)) \(unit) since \(BodyStats.fmtDate(first.entry.date))")
                        .font(.system(size: 14)).foregroundStyle(theme.muted)
                }
            }
            .card()
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Date").font(.system(size: 13)).foregroundStyle(theme.muted)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Weight (\(unit))").font(.system(size: 13)).foregroundStyle(theme.muted)
                    TextField(units == .metric ? "75.0" : "165.0", text: $value)
                        .keyboardType(.decimalPad)
                        .padding(.horizontal, 12).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
                        .accessibilityIdentifier("weightEntry")
                }
                Button("Add") { add(units) }.buttonStyle(.primarySmall).accessibilityIdentifier("addWeight")
            }
            WeightTable(rows: shown, units: units).id("weightTable")
            if desc.count > 6 { TextLink(showAll ? "Show fewer" : "Show all \(desc.count)") { showAll.toggle() } }
        }
    }

    private func add(_ units: Units) {
        let range = units == .metric ? BodyStats.Range.weightKg : BodyStats.Range.weightLb
        guard let raw = Double(value.trimmingCharacters(in: .whitespaces)), range.contains(raw) else {
            store.notify("Enter a weight between \(Logic.trimNumber(range.lowerBound)) and \(Logic.trimNumber(range.upperBound)) \(BodyStats.weightUnit(units)).")
            return
        }
        let day = BodyStats.dateStr(date)
        guard day <= BodyStats.todayStr() else {
            store.notify("Pick today or an earlier date.")
            return
        }
        let existed = store.state.weightLog.contains { $0.date == day }
        store.addWeight(date: day, kg: units == .metric ? raw : BodyStats.lbToKg(raw))
        value = ""
        store.notify(existed ? "Updated the entry for that date." : "Weight added.")
    }
}

func signed(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    if rounded == 0 { return "0.0" }
    return (rounded > 0 ? "+" : "−") + String(format: "%.1f", abs(rounded))
}

private struct WeightTable: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    var rows: [BodyStats.WeightRow]
    var units: Units
    var body: some View {
        let unit = BodyStats.weightUnit(units)
        VStack(spacing: 0) {
            HStack {
                Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                Text("Weight").frame(width: 84, alignment: .leading)
                Text("Change").frame(width: 76, alignment: .leading)
                Color.clear.frame(width: 28)
            }
            .font(.system(size: 13)).foregroundStyle(theme.muted)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            ForEach(rows) { row in
                HStack {
                    HStack(spacing: 6) {
                        Text(BodyStats.fmtDate(row.entry.date)).foregroundStyle(theme.ink)
                        if row.entry.sample == true { RowTag(text: "Sample", dashed: true) }
                        if row.entry.id == "w-onboard" { RowTag(text: "Start") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(Logic.trimNumber(BodyStats.weightValue(row.entry.kg, units))) \(unit)").foregroundStyle(theme.ink).frame(width: 84, alignment: .leading)
                    Group {
                        if let change = row.change {
                            let shown = units == .metric ? change : BodyStats.kgToLb(change)
                            Text("\(signed(shown)) \(unit)").foregroundStyle(shown > 0.05 ? Color(hex: 0xf3b37a) : shown < -0.05 ? theme.sage : theme.muted)
                        } else {
                            Text("—").foregroundStyle(theme.muted)
                        }
                    }
                    .frame(width: 76, alignment: .leading)
                    Button {
                        store.deleteWeight(row.id)
                    } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.faint).frame(width: 28, height: 28) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(BodyStats.fmtDate(row.entry.date)) entry")
                }
                .font(.system(size: 15))
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
            }
        }
        .accessibilityIdentifier("weightTable")
    }
}

struct StrengthSection: View {
    @Environment(AppStore.self) private var store
    @Environment(\.theme) private var theme
    @State private var lift: LiftId = .bench
    @State private var weight = ""
    @State private var reps = ""
    @State private var date = Date()

    var body: some View {
        let state = store.state
        let units = state.profile.units
        let unit = BodyStats.weightUnit(units)
        let info = BodyStats.liftInfo(lift)
        let all = BodyStats.liftRows(state).filter { $0.lift == lift }
        let best = BodyStats.bestPerDate(all)
        let recent = all.sorted { $0.date != $1.date ? $0.date > $1.date : $0.e1rm > $1.e1rm }.prefix(5)
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Strength", trailing: "Est. 1RM")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(BodyStats.lifts, id: \.id) { item in
                        Chip(label: item.label, on: lift == item.id) { lift = item.id }.accessibilityIdentifier("lift-\(item.id.rawValue)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("\(info.label) · estimated 1RM (\(unit))").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.muted)
                StatsLineChart(points: best.map { ChartPoint(id: $0.id, date: BodyStats.date($0.date), value: BodyStats.liftValue($0.e1rm, units), sample: $0.source == .sample) },
                               unit: unit, label: "\(info.label) estimated one-rep max over time in \(unit)")
                ChartLegend(hasSample: best.contains { $0.source == .sample })
                if let first = best.first, let last = best.last, best.count > 1 {
                    let delta = BodyStats.liftValue(last.e1rm, units) - BodyStats.liftValue(first.e1rm, units)
                    Text("Now **\(BodyStats.formatLift(last.e1rm, units))** · \(delta >= 0 ? "+" : "−")\(Logic.trimNumber(abs(delta))) \(unit) since \(BodyStats.fmtDate(first.date))")
                        .font(.system(size: 14)).foregroundStyle(theme.muted)
                }
            }
            .card()
            Kicker("Recent top sets")
            VStack(spacing: 0) {
                HStack {
                    Text("Date").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Top set").frame(width: 96, alignment: .leading)
                    Text("Est. 1RM").frame(width: 70, alignment: .leading)
                    Color.clear.frame(width: 28)
                }
                .font(.system(size: 13)).foregroundStyle(theme.muted).padding(.vertical, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                ForEach(Array(recent)) { row in
                    HStack {
                        HStack(spacing: 6) {
                            Text(BodyStats.fmtDate(row.date)).foregroundStyle(theme.ink)
                            if row.source == .sample { RowTag(text: "Sample", dashed: true) }
                            if row.source == .workout { RowTag(text: "Workout") }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(BodyStats.formatLift(row.weight, units)) × \(row.reps)").foregroundStyle(theme.ink).frame(width: 96, alignment: .leading)
                        Text(BodyStats.formatLift(row.e1rm, units)).foregroundStyle(theme.ink).frame(width: 70, alignment: .leading)
                        if row.source == .workout {
                            Color.clear.frame(width: 28)
                        } else {
                            Button { store.deleteLift(row.id) } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.faint).frame(width: 28, height: 28) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete \(BodyStats.fmtDate(row.date)) set")
                        }
                    }
                    .font(.system(size: 15))
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.line).frame(height: 1) }
                }
                if recent.isEmpty { Fine("No sets yet. Log one below.").padding(.vertical, 10) }
            }
            Kicker("Log a \(info.label.lowercased()) set")
            HStack(alignment: .bottom, spacing: 10) {
                numberField("Weight (\(unit))", text: $weight, id: "liftWeight")
                numberField("Reps", text: $reps, id: "liftReps").frame(width: 80)
            }
            HStack(alignment: .center, spacing: 10) {
                DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date).labelsHidden()
                Spacer()
                Button("Log") { log(units) }.buttonStyle(.primarySmall).accessibilityIdentifier("logLift")
            }
            if let w = Double(weight), let r = Int(reps), w > 0, r >= 1, r <= 20 {
                let lb = units == .metric ? w / BodyStats.kgPerLb : w
                Text("Est. 1RM \(BodyStats.formatLift(BodyStats.epley(lb, r), units))").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.accent2)
            }
            Fine("Epley: 1RM = weight × (1 + reps ÷ 30). Workouts you finish in the app that include \(info.label.lowercased()) are added automatically.")
        }
    }

    private func numberField(_ label: String, text: Binding<String>, id: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13)).foregroundStyle(theme.muted)
            TextField("", text: text)
                .keyboardType(.decimalPad)
                .padding(.horizontal, 12).frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.bgDeep))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.line))
                .accessibilityIdentifier(id)
        }
    }

    private func log(_ units: Units) {
        let range = units == .metric ? BodyStats.Range.liftKg : BodyStats.Range.liftLb
        guard let w = Double(weight.trimmingCharacters(in: .whitespaces)), range.contains(w),
              let r = Int(reps.trimmingCharacters(in: .whitespaces)), BodyStats.Range.reps.contains(r) else {
            store.notify("Enter a weight (\(Logic.trimNumber(range.lowerBound))–\(Logic.trimNumber(range.upperBound)) \(BodyStats.weightUnit(units))) and reps (1–20).")
            return
        }
        let day = BodyStats.dateStr(date)
        guard day <= BodyStats.todayStr() else {
            store.notify("Pick today or an earlier date.")
            return
        }
        store.addLift(lift, date: day, weightLb: units == .metric ? w / BodyStats.kgPerLb : w, reps: r)
        weight = ""
        reps = ""
        store.notify("\(BodyStats.liftInfo(lift).label) set logged.")
    }
}
