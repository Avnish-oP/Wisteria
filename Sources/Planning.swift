import Foundation

enum ReminderRepeat: String, Codable, CaseIterable {
    case once = "Once", daily = "Daily", weekly = "Weekly"
}

struct Reminder: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var scheduled = Date.now.addingTimeInterval(300)
    var repetition = ReminderRepeat.once
    var linkedTask: UUID?
    var snoozedUntil: Date?
    var done = false
    var announced = false

    var dueDate: Date { snoozedUntil ?? scheduled }

    func isDue(at now: Date) -> Bool { !done && dueDate <= now }

    mutating func snooze(until date: Date) {
        snoozedUntil = date
        announced = false
    }

    mutating func complete(at now: Date, calendar: Calendar = .current) {
        snoozedUntil = nil
        announced = false
        guard repetition != .once else { done = true; return }
        let interval = repetition == .daily ? 1 : 7
        let days = calendar.dateComponents([.day], from: scheduled, to: max(now, scheduled)).day ?? 0
        // Advance from the original scheduled time, even after a long snooze.
        let offset = max(interval, days / interval * interval)
        guard let candidate = calendar.date(byAdding: .day, value: offset, to: scheduled),
              let next = calendar.date(byAdding: .day, value: candidate > now ? offset : offset + interval,
                                       to: scheduled) else { done = true; return }
        scheduled = next
    }
}

struct LearningEntry: Codable, Identifiable {
    var id = UUID()
    var date = Date.now
    var units: Int
    var workItem: UUID?
}

struct LearningObjective: Codable, Identifiable {
    var id = UUID()
    var title = ""
    var unit = "lessons"
    var target = 12
    var start = Calendar.current.startOfDay(for: .now)
    var deadline: Date?
    var entries: [LearningEntry] = []

    var completed: Int { entries.reduce(0) { $0 + $1.units } }
    var isComplete: Bool { completed >= target }

    func expected(at date: Date, calendar: Calendar = .current) -> Int? {
        guard let deadline else { return nil }
        let firstDay = calendar.startOfDay(for: start)
        let lastDay = calendar.startOfDay(for: deadline)
        let length = max(1, calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0)
        let passed = max(0, calendar.dateComponents([.day], from: firstDay,
                                                    to: calendar.startOfDay(for: date)).day ?? 0)
        return Int(Double(target) * Double(min(passed, length)) / Double(length))
    }

    var pace: String {
        guard let expected = expected(at: .now) else { return "No target date" }
        let difference = completed - expected
        if isComplete { return "Target reached" }
        if difference < 0 { return "\(-difference) behind pace" }
        return difference == 0 ? "On pace" : "\(difference) ahead of pace"
    }
}

enum ReviewPeriod: String, CaseIterable {
    case week = "Week", month = "Month"

    func range(offset: Int, now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        let component: Calendar.Component = self == .week ? .weekOfYear : .month
        let date = calendar.date(byAdding: component, value: offset, to: now) ?? now
        return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }
}

struct ReviewSnapshot {
    let workspace: Workspace
    let period: DateInterval
    let now: Date
    var end: Date { min(now, period.end) }

    func contains(_ date: Date) -> Bool { date >= period.start && date < period.end && date <= now }

    var finished: [WorkItem] { workspace.items.filter { $0.completed.map(contains) ?? false } }

    var carryover: [WorkItem] {
        workspace.items.filter { item in
            guard let deadline = item.deadline, contains(deadline), !item.inbox else { return false }
            return item.completed.map { $0 >= period.end || $0 > now } ?? true
        }
    }

    func time(_ focus: Focus) -> TimeInterval {
        // New sessions record active segments. Legacy sessions carry just a total.
        let factor = focus.correctedDuration.map { $0 / max(0.001, focus.accrued) } ?? 1
        if let segments = focus.segments {
            let intervals = segments + (focus.runningSince.map { [DateInterval(start: $0, end: max($0, now))] } ?? [])
            return factor * intervals.reduce(0) { sum, interval in
                sum + max(0, min(interval.end, end).timeIntervalSince(max(interval.start, period.start)))
            }
        }
        guard contains(focus.ended ?? focus.started) else { return 0 }
        return focus.correctedDuration ?? focus.elapsed(at: now)
    }

    var sessions: [Focus] {
        (workspace.history + (workspace.focus.map { [$0] } ?? [])).filter { time($0) > 0 || ($0.ended.map(contains) ?? false) }
    }

    var total: TimeInterval { sessions.reduce(0) { $0 + time($1) } }

    func group(for focus: Focus) -> String {
        guard let item = workspace.items.first(where: { $0.id == focus.item }) else { return "Other work" }
        if let id = item.objective, let goal = workspace.objectives.first(where: { $0.id == id }) {
            return goal.title
        }
        return item.project.flatMap { id in workspace.projects.first(where: { $0.id == id })?.name }
            ?? "Standalone tasks"
    }
}
