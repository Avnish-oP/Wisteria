import Foundation

@main struct WorkflowChecks {
    static func main() async throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date.now
        let day: TimeInterval = 86400
        let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let file = path.appending(path: "workspace.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        // The first release had no reminders, learning objectives, or focus segments.
        try Data(#"{"items":[],"projects":[],"history":[]}"#.utf8).write(to: file)
        let store = WorkStore(url: file)
        precondition(store.error == nil)
        let project = Project(name: "Portfolio")
        let big = WorkItem(title: "Build portfolio", project: project.id, minutes: 120)
        let step = WorkItem(title: "Write the first caption", project: project.id, parent: big.id,
                            minutes: 10)
        let idea = Project(name: "Future idea", status: .idea)
        let ideaTask = WorkItem(title: "Research an idea", project: idea.id)
        let manual = WorkItem(title: "Send the draft")
        let carryover = WorkItem(title: "Check screenshots", deadline: now.addingTimeInterval(-day))
        let lesson = LearningObjective(title: "Learn Swift", target: 12,
                                      start: calendar.startOfDay(for: now.addingTimeInterval(-21 * day)),
                                      deadline: calendar.startOfDay(for: now.addingTimeInterval(21 * day)),
                                      entries: [LearningEntry(units: 5)])
        let lessonTask = WorkItem(title: "Finish lesson 6", objective: lesson.id)
        let reminder = Reminder(title: "Send weekly draft", scheduled: now.addingTimeInterval(-60),
                                repetition: .weekly, linkedTask: manual.id)
        precondition(store.update {
            $0.projects = [project, idea]
            $0.items = [big, step, ideaTask, manual, carryover, lessonTask]
            $0.objectives = [lesson]
            $0.reminders = [reminder]
            $0.start(step.id, at: now.addingTimeInterval(-600))
        })
        precondition(store.dueReminders == [reminder.id])
        precondition(store.update { $0.reminders[0].announced = true })
        let reopened = WorkStore(url: file)
        reopened.refreshReminders(at: now)
        precondition(reopened.dueReminders == [reminder.id])
        precondition(reopened.data.reminders[0].linkedTask == manual.id)
        precondition(reopened.update { $0.reminders[0].snooze(until: now.addingTimeInterval(60)) })
        precondition(reopened.dueReminders.isEmpty)
        reopened.refreshReminders(at: now.addingTimeInterval(61))
        precondition(reopened.dueReminders == [reminder.id])
        precondition(reopened.update { $0.reminders[0].complete(at: now.addingTimeInterval(61), calendar: calendar) })
        precondition(reopened.data.reminders.count == 1 && !reopened.data.reminders[0].done)
        precondition(reopened.data.reminders[0].scheduled ==
                     calendar.date(byAdding: .day, value: 7, to: reminder.scheduled))
        var once = Reminder(title: "One time", scheduled: now)
        once.complete(at: now)
        precondition(once.done && !once.isDue(at: now))
        precondition(lesson.expected(at: now, calendar: calendar) == 6)
        precondition(!reopened.data.ranked(at: now).contains { $0.id == ideaTask.id })
        precondition(reopened.data.learningGap(lessonTask, at: now) == 1)
        precondition(reopened.update { workspace in
            workspace.focus?.pause(at: now.addingTimeInterval(-300))
            workspace.focus?.runningSince = now.addingTimeInterval(-120)
            workspace.complete(step.id, at: now)
            workspace.complete(manual.id, at: now)
            workspace.objectives[0].entries.append(LearningEntry(units: 1))
        })
        precondition(reopened.data.objectives[0].completed == 6)
        precondition(reopened.data.items.first?.completed == nil)
        precondition(reopened.data.history.first?.accrued == 420)
        let window = DateInterval(start: now.addingTimeInterval(-2 * day),
                                  end: now.addingTimeInterval(day))
        var review = ReviewSnapshot(workspace: reopened.data, period: window, now: now)
        precondition(review.total == 420 && review.finished.count == 1)
        precondition(review.carryover.map(\.id) == [carryover.id])
        precondition(review.group(for: review.sessions[0]) == project.name)
        precondition(reopened.update { $0.history[0].correctedDuration = 300 })
        review = ReviewSnapshot(workspace: reopened.data, period: window, now: now)
        precondition(review.total == 300)
        let partial = DateInterval(start: now.addingTimeInterval(-60), end: now)
        let split = ReviewSnapshot(workspace: reopened.data, period: partial, now: now)
        precondition(abs(split.total - 60 * 300 / 420) < 0.01)
        precondition(reopened.update { workspace in
            workspace.complete(lessonTask.id, at: now)
            workspace.complete(lessonTask.id, at: now)
        })
        precondition(WorkStore(url: file).data.objectives[0].completed == 7)
        precondition(reopened.update { $0.reopen(lessonTask.id) })
        precondition(reopened.data.objectives[0].completed == 6)
        let learningStep = WorkItem(title: "Open an exercise", parent: lessonTask.id, objective: lesson.id)
        precondition(reopened.update {
            $0.items.append(learningStep)
            $0.complete(learningStep.id, at: now)
        })
        precondition(reopened.data.objectives[0].completed == 6)
        let list = try parseSuggestions(#"["Read about optionals","Practice optional binding","Practice optional binding"]"#,
                                        limit: 5)
        precondition(list == ["Read about optionals", "Practice optional binding"])
        let bullets = try parseSuggestions("1. Pick a topic\n2. Write a paragraph", limit: 3)
        precondition(bullets == ["Pick a topic", "Write a paragraph"])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SuggestionStub.self]
        let session = URLSession(configuration: config)
        let lessons = try await requestSuggestions(.lessons(title: "Learn Swift", unit: "lessons"),
                                                   key: "fixture", session: session)
        precondition(lessons.count == 2)
        do {
            _ = try await requestSuggestions(.smallerSteps(title: "Build a site", minutes: 10),
                                             key: "fixture-rate-limit", session: session)
            preconditionFailure("Expected the rate limit to surface")
        } catch SuggestionError.http(429) {}
        try recurrenceChecks()
        print("Passed automatic learning progress, reopen, AI list parsing, and mocked OpenRouter requests.")
        print("Passed workspace migration, task eligibility, reminder persistence, snooze and recurrence, learning pace, focus intervals, and Review corrections.")
    }

    static func recurrenceChecks() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        func date(_ day: Int, hour: Int = 9) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!
        }
        let saturday = date(7)
        let monday = date(9)
        let wednesday = date(11)
        precondition(ReminderRepeat.alternateDays.next(after: saturday, anchor: saturday, weekdays: [],
                                                       calendar: calendar) == monday)
        var repeating = Reminder()
        repeating.scheduled = monday
        repeating.repetition = .weekdays
        repeating.weekdays = [2, 4, 6]
        repeating.snooze(until: date(10))
        repeating.complete(at: date(10), calendar: calendar)
        precondition(repeating.scheduled == wednesday)

        var workspace = Workspace()
        var rule = TaskSeries(template: WorkItem(title: "Practice"), anchor: monday)
        workspace.series = [rule]
        workspace.reconcileSeries(at: monday, calendar: calendar)
        let first = workspace.items[0]
        let step = WorkItem(title: "Exercise", parent: first.id, minutes: 10)
        workspace.items.append(step)
        workspace.start(step.id, at: monday)
        workspace.stop(at: monday.addingTimeInterval(600))
        precondition(workspace.taskTime(first.id, at: monday) == 600)
        workspace.reconcileSeries(at: wednesday, calendar: calendar)
        workspace.reconcileSeries(at: wednesday, calendar: calendar)
        precondition(workspace.items.count == 3 && workspace.reminders.count == 2)
        precondition(workspace.items[0].outcome == .missed && workspace.reminders[0].done)
        let current = workspace.items[2]
        precondition(workspace.taskTime(current.id, at: wednesday) == 0)
        precondition(workspace.descendants(of: current.id).isEmpty)
        precondition(!workspace.eligible(step, at: wednesday))
        let copied = try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(workspace))
        precondition(copied.series[0].generatedThrough == workspace.series[0].generatedThrough)

        rule.policy = .carry
        rule.customMinute = 18 * 60
        workspace = Workspace()
        workspace.series = [rule]
        workspace.reconcileSeries(at: wednesday, calendar: calendar)
        precondition(workspace.items.count == 2)
        precondition(workspace.items[0].outcome == nil)
        precondition(workspace.reminders.map(\.scheduled) == [date(9, hour: 18), date(11, hour: 18)])
        let parent = workspace.items[0]
        let child = WorkItem(title: "Part one", parent: parent.id)
        workspace.items.append(child)
        workspace.start(child.id, at: monday)
        workspace.complete(parent.id, at: monday.addingTimeInterval(300))
        precondition(workspace.focus == nil && workspace.items.last?.completed != nil)
        precondition(workspace.taskTime(parent.id, at: wednesday) == 300)
        precondition(workspace.reminders[0].done && !workspace.reminders[1].done)

        workspace.closeOccurrence(workspace.items[1].id, as: .skipped, at: wednesday)
        precondition(workspace.items[1].outcome == .skipped && workspace.reminders[1].done)
        print("Passed alternate days across daylight saving, selected weekdays, both missed policies, recurrence persistence, and subtask rollups.")
    }

}

final class SuggestionStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let code = request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture" ? 200 : 429
        let response = HTTPURLResponse(url: request.url!, statusCode: code,
                                       httpVersion: nil, headerFields: nil)!
        let payload = #"{"choices":[{"message":{"content":"[\"Read about optionals\",\"Practice optional binding\"]"}}]}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
