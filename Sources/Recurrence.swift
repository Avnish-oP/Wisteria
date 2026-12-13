import Foundation

extension ReminderRepeat {
    func includes(_ date: Date, from anchor: Date, weekdays: Set<Int>, calendar: Calendar) -> Bool {
        let day = calendar.startOfDay(for: date)
        let start = calendar.startOfDay(for: anchor)
        guard day >= start else { return false }
        let offset = calendar.dateComponents([.day], from: start, to: day).day ?? 0
        switch self {
        case .once: return offset == 0
        case .daily: return true
        case .alternateDays: return offset.isMultiple(of: 2)
        case .weekly: return offset.isMultiple(of: 7)
        case .weekdays: return weekdays.contains(calendar.component(.weekday, from: day))
        }
    }

    func next(after date: Date, anchor: Date, weekdays: Set<Int>,
              calendar: Calendar = .current) -> Date? {
        guard self != .once else { return nil }
        let start = max(calendar.startOfDay(for: date), calendar.startOfDay(for: anchor))
        let time = calendar.dateComponents([.hour, .minute, .second], from: anchor)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  includes(day, from: anchor, weekdays: weekdays, calendar: calendar),
                  let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: anchor), to: day).day,
                  let shifted = calendar.date(byAdding: .day, value: days, to: anchor) else { continue }
            let shiftedTime = calendar.dateComponents([.hour, .minute, .second], from: shifted)
            let candidate = shiftedTime == time ? shifted :
                calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0,
                              second: time.second ?? 0, of: day) ?? shifted
            if candidate > date { return candidate }
        }
        return nil
    }
}

enum MissedPolicy: String, Codable, CaseIterable {
    case fresh = "Fresh start", carry = "Carry forward"
}

enum OccurrenceOutcome: String, Codable {
    case missed = "Missed", skipped = "Skipped"
}

struct TaskSeries: Identifiable, Codable {
    var id = UUID()
    var template = WorkItem(title: "")
    var anchor = Date()
    var repetition = ReminderRepeat.weekdays
    var weekdays: Set<Int> = [2, 4, 6]
    var policy = MissedPolicy.fresh
    var customMinute: Int?
    var generatedThrough: Date?

    func clock(on day: Date, defaultMinute: Int, calendar: Calendar) -> Date {
        let minute = customMinute ?? defaultMinute
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60,
                             second: 0, of: day) ?? day
    }
}

extension Workspace {
    mutating func setDefaultReminderTime(_ minute: Int) {
        defaultReminderMinute = minute
        for rule in series where rule.customMinute == nil { updateReminderTimes(for: rule) }
    }

    mutating func updateReminderTimes(for rule: TaskSeries, now: Date = .now, calendar: Calendar = .current) {
        for index in reminders.indices where reminders[index].automatic == true
            && !reminders[index].done && !reminders[index].announced && reminders[index].scheduled > now {
            let id = reminders[index].linkedTask
            guard let itemIndex = items.firstIndex(where: { $0.id == id && $0.seriesID == rule.id }),
                  let day = items[itemIndex].occurrenceDay else { continue }
            let date = rule.clock(on: day, defaultMinute: defaultReminderMinute, calendar: calendar)
            reminders[index].scheduled = date
            items[itemIndex].deadline = date
        }
    }

    mutating func reconcileSeries(at now: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        for index in series.indices {
            let rule = series[index]
            let anchor = calendar.startOfDay(for: rule.anchor)
            var day = rule.generatedThrough.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) } ?? anchor
            day = max(day, anchor)
            guard day <= today else { continue }
            while day <= today {
                if rule.repetition.includes(day, from: anchor, weekdays: rule.weekdays, calendar: calendar) {
                    if rule.policy == .fresh {
                        let expired = items.filter {
                            $0.seriesID == rule.id && $0.completed == nil && $0.outcome == nil
                        }.map(\.id)
                        let expiration = rule.clock(on: day, defaultMinute: defaultReminderMinute, calendar: calendar)
                        for id in expired { closeOccurrence(id, as: .missed, at: min(now, expiration)) }
                    }
                    var occurrence = rule.template
                    occurrence.id = UUID()
                    occurrence.created = day
                    occurrence.seriesID = rule.id
                    occurrence.occurrenceDay = day
                    occurrence.deadline = rule.clock(on: day, defaultMinute: defaultReminderMinute, calendar: calendar)
                    items.append(occurrence)
                    var alert = Reminder()
                    alert.title = occurrence.title
                    alert.scheduled = occurrence.deadline ?? day
                    alert.linkedTask = occurrence.id
                    alert.automatic = true
                    reminders.append(alert)
                }
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > day else { break }
                day = nextDay
            }
            series[index].generatedThrough = today
        }
    }

    mutating func closeOccurrence(_ id: UUID, as outcome: OccurrenceOutcome, at now: Date) {
        guard let index = items.firstIndex(where: { $0.id == id && $0.seriesID != nil }),
              items[index].completed == nil, items[index].outcome == nil else { return }
        items[index].outcome = outcome
        if let focus, ([id] + descendants(of: id)).contains(focus.item) { stop(at: now) }
        finishAutomaticAlert(for: id)
    }

    mutating func finishAutomaticAlert(for id: UUID) {
        for index in reminders.indices where reminders[index].automatic == true && reminders[index].linkedTask == id {
            reminders[index].done = true
        }
    }
}
