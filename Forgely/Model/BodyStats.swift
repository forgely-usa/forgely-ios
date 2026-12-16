import Foundation

enum BodyDefaults {
    static let gender: Gender = .na
    static let units: Units = .imperial
    static let heightCm: Double = 175
    static let weightKg: Double = 75
}

extension Gender {
    var label: String { switch self { case .male: "Male"; case .female: "Female"; case .nonbinary: "Non-binary"; case .na: "Prefer not to say" } }
}

enum BodyStats {
    static let kgPerLb = 0.45359237
    static func lbToKg(_ lb: Double) -> Double { lb * kgPerLb }
    static func kgToLb(_ kg: Double) -> Double { kg / kgPerLb }
    static func round1(_ value: Double) -> Double { (value * 10).rounded() / 10 }

    enum Range {
        static let heightCm: ClosedRange<Double> = 122...229
        static let weightKg: ClosedRange<Double> = 30...300
        static let weightLb: ClosedRange<Double> = 66...660
        static let liftLb: ClosedRange<Double> = 5...900
        static let liftKg: ClosedRange<Double> = 2.5...410
        static let reps: ClosedRange<Int> = 1...20
    }

    static func cmToFtIn(_ cm: Double) -> (ft: Int, inch: Int) {
        let totalIn = Int((cm / 2.54).rounded())
        return (totalIn / 12, totalIn % 12)
    }

    static func ftInToCm(_ ft: Double, _ inch: Double) -> Double { (ft * 12 + inch) * 2.54 }

    static func formatHeight(_ cm: Double, _ units: Units) -> String {
        if units == .metric { return "\(Int(cm.rounded())) cm" }
        let parts = cmToFtIn(cm)
        return "\(parts.ft)′ \(parts.inch)″"
    }

    static func weightValue(_ kg: Double, _ units: Units) -> Double { units == .metric ? round1(kg) : round1(kgToLb(kg)) }
    static func formatWeight(_ kg: Double, _ units: Units) -> String { "\(Logic.trimNumber(weightValue(kg, units))) \(weightUnit(units))" }
    static func liftValue(_ lb: Double, _ units: Units) -> Double { units == .metric ? (lbToKg(lb) * 2).rounded() / 2 : lb.rounded() }
    static func formatLift(_ lb: Double, _ units: Units) -> String { "\(Logic.trimNumber(liftValue(lb, units))) \(weightUnit(units))" }
    static func weightUnit(_ units: Units) -> String { units == .metric ? "kg" : "lb" }

    /// Epley estimated one-rep max: weight × (1 + reps / 30). A single is its own max.
    static func epley(_ weight: Double, _ reps: Int) -> Double {
        reps <= 1 ? weight : weight * (1 + Double(reps) / 30)
    }

    // MARK: Body form

    struct Form: Equatable {
        var gender: Gender?
        var units: Units = .imperial
        var ft = ""
        var inch = ""
        var cm = ""
        var wt = ""
    }

    static func form(from p: Profile) -> Form {
        guard p.bodyStatsSet else { return Form(gender: nil, units: p.units) }
        let parts = cmToFtIn(p.heightCm)
        return Form(gender: p.gender, units: p.units, ft: String(parts.ft), inch: String(parts.inch), cm: String(Int(p.heightCm.rounded())), wt: Logic.trimNumber(weightValue(p.weightKg, p.units)))
    }

    enum Parse: Equatable {
        case ok(heightCm: Double, weightKg: Double)
        case invalid(heightError: String?, weightError: String?)

        var isOK: Bool { if case .ok = self { return true } else { return false } }
        var heightError: String? { if case let .invalid(h, _) = self { return h } else { return nil } }
        var weightError: String? { if case let .invalid(_, w) = self { return w } else { return nil } }
    }

    private static func num(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let value = Double(t), value.isFinite else { return nil }
        return value
    }

    static func parse(_ form: Form) -> Parse {
        var heightCm = Double.nan
        var heightError: String?
        if form.units == .metric {
            if let cm = num(form.cm) { heightCm = cm } else { heightError = "Enter your height in cm." }
        } else {
            let inchText = form.inch.trimmingCharacters(in: .whitespaces)
            let inch = inchText.isEmpty ? 0 : num(inchText)
            if let ft = num(form.ft), let inch, inch >= 0, inch < 12, ft == ft.rounded() {
                heightCm = ftInToCm(ft, inch)
            } else {
                heightError = "Enter feet and inches (inches 0–11)."
            }
        }
        if heightError == nil && (heightCm < Range.heightCm.lowerBound - 0.5 || heightCm > Range.heightCm.upperBound + 0.5) {
            heightError = form.units == .metric ? "Enter a height between 122 and 229 cm." : "Enter a height between 4′0″ and 7′6″."
        }
        var weightKg = Double.nan
        var weightError: String?
        if let raw = num(form.wt) {
            if form.units == .metric {
                weightKg = raw
                if !Range.weightKg.contains(raw) { weightError = "Enter a weight between 30 and 300 kg." }
            } else {
                weightKg = lbToKg(raw)
                if !Range.weightLb.contains(raw) { weightError = "Enter a weight between 66 and 660 lb." }
            }
        } else {
            weightError = "Enter your weight in \(weightUnit(form.units))."
        }
        if heightError != nil || weightError != nil { return .invalid(heightError: heightError, weightError: weightError) }
        return .ok(heightCm: (heightCm * 10).rounded() / 10, weightKg: (weightKg * 100).rounded() / 100)
    }

    static func switchUnits(_ form: Form, to units: Units) -> Form {
        if form.units == units { return form }
        var next = form
        next.units = units
        let hasHeight = form.units == .metric ? !form.cm.trimmingCharacters(in: .whitespaces).isEmpty : !form.ft.trimmingCharacters(in: .whitespaces).isEmpty
        let cmNow: Double? = form.units == .metric ? num(form.cm) : num(form.ft).map { ftInToCm($0, num(form.inch) ?? 0) }
        if hasHeight, let cmNow, cmNow > 0 {
            let parts = cmToFtIn(cmNow)
            next.ft = String(parts.ft)
            next.inch = String(parts.inch)
            next.cm = String(Int(cmNow.rounded()))
        }
        if let w = num(form.wt), w > 0 {
            next.wt = Logic.trimNumber(units == .metric ? round1(lbToKg(w)) : round1(kgToLb(w)))
        }
        return next
    }

    // MARK: Dates (yyyy-MM-dd in the device's calendar, like the web build)

    static func dateStr(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func todayStr() -> String { dateStr(Date()) }

    static func date(_ str: String) -> Date {
        let parts = str.split(separator: "-").compactMap { Int($0) }
        var c = DateComponents()
        c.year = parts.count > 0 ? parts[0] : 1970
        c.month = parts.count > 1 ? parts[1] : 1
        c.day = parts.count > 2 ? parts[2] : 1
        c.hour = 12
        return Calendar(identifier: .gregorian).date(from: c) ?? Date()
    }

    static func fmtDate(_ str: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d"
        return f.string(from: date(str))
    }

    static func daysAgo(_ n: Int, now: Date = Date()) -> String {
        let cal = Calendar(identifier: .gregorian)
        let start = cal.startOfDay(for: now)
        return dateStr(cal.date(byAdding: .day, value: -n, to: start)!.addingTimeInterval(12 * 3600))
    }

    // MARK: Weight log

    static func upsertWeight(_ log: [WeightEntry], date: String, kg: Double, id: String? = nil) -> [WeightEntry] {
        let existing = log.first { $0.date == date }
        let rest = log.filter { $0.date != date }
        return rest + [WeightEntry(id: id ?? existing?.id ?? Logic.uid("w"), date: date, kg: kg, sample: nil)]
    }

    struct WeightRow: Identifiable, Hashable { var entry: WeightEntry; var change: Double?; var id: String { entry.id } }

    static func weightRows(_ log: [WeightEntry]) -> [WeightRow] {
        let sorted = log.sorted { $0.date < $1.date }
        return sorted.enumerated().map { index, entry in
            WeightRow(entry: entry, change: index == 0 ? nil : entry.kg - sorted[index - 1].kg)
        }
    }

    // MARK: Lifts

    struct LiftInfo { var id: LiftId; var label: String; var names: [String]; var base: Double }

    static let lifts: [LiftInfo] = [
        LiftInfo(id: .bench, label: "Bench", names: ["bench press"], base: 155),
        LiftInfo(id: .squat, label: "Squat", names: ["back squat", "squat"], base: 185),
        LiftInfo(id: .deadlift, label: "Deadlift", names: ["deadlift", "conventional deadlift"], base: 225),
        LiftInfo(id: .ohp, label: "Overhead press", names: ["overhead press", "military press"], base: 95),
    ]

    static func liftInfo(_ id: LiftId) -> LiftInfo { lifts.first { $0.id == id }! }

    static func liftId(forName name: String) -> LiftId? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        return lifts.first { $0.names.contains(n) }?.id
    }

    enum LiftSource: String { case sample, logged, workout }

    struct LiftRow: Identifiable, Hashable {
        var id: String
        var lift: LiftId
        var date: String
        var weight: Double
        var reps: Int
        var e1rm: Double
        var source: LiftSource
    }

    static func liftRows(_ state: AppState) -> [LiftRow] {
        var rows = state.liftLog.map { LiftRow(id: $0.id, lift: $0.lift, date: $0.date, weight: $0.weight, reps: $0.reps, e1rm: epley($0.weight, $0.reps), source: $0.sample == true ? .sample : .logged) }
        for key in state.logs.keys.sorted() {
            guard let log = state.logs[key], log.seeded != true, let stamp = log.finishedAt ?? log.startedAt else { continue }
            let parts = key.split(separator: ":").map(String.init)
            guard parts.count == 3, let dayIndex = Int(parts[2]), let program = Logic.getProgram(state, parts[0]), dayIndex < program.days.count else { continue }
            for exercise in program.days[dayIndex].exercises {
                guard let lift = liftId(forName: exercise.name) else { continue }
                let done = (log.sets[exercise.id] ?? []).filter { $0.done && $0.reps > 0 && $0.weight > 0 }
                guard let first = done.first else { continue }
                let top = done.reduce(first) { epley($1.weight, $1.reps) > epley($0.weight, $0.reps) ? $1 : $0 }
                rows.append(LiftRow(id: "wk:\(key):\(exercise.id)", lift: lift, date: dateStr(Date(timeIntervalSince1970: stamp / 1000)), weight: top.weight, reps: top.reps, e1rm: epley(top.weight, top.reps), source: .workout))
            }
        }
        return rows
    }

    static func bestPerDate(_ rows: [LiftRow]) -> [LiftRow] {
        var map: [String: LiftRow] = [:]
        for row in rows where map[row.date].map({ row.e1rm > $0.e1rm }) ?? true { map[row.date] = row }
        return map.values.sorted { $0.date < $1.date }
    }

    // MARK: Sample history (flagged sample: true, clearable from Profile)

    static func seedSample(_ experience: Experience, kg: Double, now: Date = Date()) -> (weightLog: [WeightEntry], liftLog: [LiftEntry]) {
        let offsets = [1.9, 1.5, 1.2, 0.8, 0.5, 0.3]
        let weightLog = offsets.enumerated().map { index, offset in
            WeightEntry(id: "sample-w-\(index)", date: daysAgo((offsets.count - index) * 7, now: now), kg: ((kg + offset) * 10).rounded() / 10, sample: true)
        }
        var liftLog: [LiftEntry] = []
        for lift in lifts {
            let top = Logic.scaleWeight(lift.base, experience)
            let shift = lift.id == .squat ? 1 : lift.id == .deadlift ? 2 : lift.id == .ohp ? 3 : 0
            for index in 0..<6 {
                let factor = 0.86 + Double(index) * 0.028
                liftLog.append(LiftEntry(id: "sample-l-\(lift.id.rawValue)-\(index)", lift: lift.id, date: daysAgo((6 - index) * 7 + shift, now: now),
                                         weight: max(5, (top * factor / 5).rounded() * 5), reps: index % 3 == 2 ? 3 : 5, sample: true))
            }
        }
        return (weightLog, liftLog)
    }
}
