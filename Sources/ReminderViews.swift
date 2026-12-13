import SwiftUI

extension Assistant {
    var reminders: some View {
        Group {
            heading("Reminders")
            Button("New reminder") {
                reminder = Reminder()
                state.route = .reminderEditor
            }.buttonStyle(ActionStyle(primary: true))
            let scheduled = store.data.reminders.filter { !$0.done }.sorted { $0.dueDate < $1.dueDate }
            if scheduled.isEmpty {
                Text("No reminders scheduled").foregroundStyle(muted).glassCard()
            }
            ForEach(scheduled) { reminder in
                reminderCard(reminder)
            }
            let completed = store.data.reminders.filter(\.done)
            if !completed.isEmpty {
                DisclosureGroup("Completed reminders") {
                    ForEach(completed) { item in Text(item.title).padding(.top, 4) }
                }.glassCard()
            }
        }
    }

    func reminderCard(_ item: Reminder) -> some View {
        let due = store.dueReminders.contains(item.id)
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(item.title, systemImage: due ? "bell.badge.fill" : "bell")
                    .font(.headline).foregroundStyle(due ? ember : ivory)
                Spacer()
                if item.automatic != true {
                    Button("Edit") { reminder = item; state.route = .reminderEditor }
                        .buttonStyle(ActionStyle())
                }
            }
            let label = due ? "Due" : item.snoozedUntil == nil ? "Scheduled" : "Snoozed until"
            Text(label + " · " + item.dueDate.formatted(date: .abbreviated, time: .shortened) +
                 (item.repetition == .once ? "" : " · " + item.repetition.rawValue))
                .font(.caption).foregroundStyle(muted)
            if let id = item.linkedTask, let task = store.data.items.first(where: { $0.id == id }) {
                Button { edit(task) } label: { Label(task.title, systemImage: "link") }
                    .buttonStyle(.plain).foregroundStyle(ember)
            }
            if due {
                HStack {
                    if item.automatic == true, let id = item.linkedTask,
                       let task = store.data.items.first(where: { $0.id == id }) {
                        Button("Start focus") { start(id) }.buttonStyle(ActionStyle(primary: true))
                            .disabled(!store.data.eligible(task, at: .now))
                        Button("Complete") { finish(task) }.buttonStyle(ActionStyle())
                        Menu("More") {
                            Button("Skip today") { store.update { $0.closeOccurrence(id, as: .skipped, at: .now) } }
                            Button("Dismiss") { changeReminder(item.id) { $0.done = true } }
                        }.fixedSize()
                    } else {
                        Button("Done") { changeReminder(item.id) { $0.complete(at: .now) } }
                            .buttonStyle(ActionStyle(primary: true))
                    }
                    Menu("Snooze") {
                        Button("1 minute") { snooze(item.id, minutes: 1) }
                        Button("10 minutes") { snooze(item.id, minutes: 10) }
                        Button("1 hour") { snooze(item.id, minutes: 60) }
                        Button("Tomorrow morning") {
                            let calendar = Calendar.current
                            let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
                            let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
                            changeReminder(item.id) { $0.snooze(until: morning ?? tomorrow) }
                        }
                    }.fixedSize()
                }
            }
        }.glassCard()
    }

    func changeReminder(_ id: UUID, _ change: (inout Reminder) -> Void) {
        store.update { data in
            guard let index = data.reminders.firstIndex(where: { $0.id == id }) else { return }
            change(&data.reminders[index])
        }
    }

    func snooze(_ id: UUID, minutes: Int) {
        changeReminder(id) { $0.snooze(until: .now.addingTimeInterval(Double(minutes * 60))) }
    }

    var reminderEditor: some View {
        Group {
            heading(store.data.reminders.contains(where: { $0.id == reminder.id }) ? "Edit reminder" : "New reminder")
            VStack(alignment: .leading, spacing: 12) {
                TextField("What should Wisteria remind you about?", text: $reminder.title)
                    .textFieldStyle(.roundedBorder)
                DatePicker("Remind me at", selection: $reminder.scheduled)
                RepeatPicker(repetition: $reminder.repetition, weekdays: Binding(
                    get: { reminder.weekdays ?? [] }, set: { reminder.weekdays = $0 }),
                    anchor: reminder.scheduled)
                Picker("Linked task", selection: $reminder.linkedTask) {
                    Text("None").tag(nil as UUID?)
                    ForEach(store.data.items) { task in Text(task.title).tag(Optional(task.id)) }
                }
            }.glassCard()
            HStack {
                Button("Save reminder", action: saveReminder)
                    .buttonStyle(ActionStyle(primary: true)).disabled(clean(reminder.title).isEmpty ||
                        (reminder.repetition == .weekdays && (reminder.weekdays ?? []).isEmpty))
                Button("Cancel") { state.route = .reminders }.buttonStyle(ActionStyle())
            }
        }
    }

    func saveReminder() {
        reminder.title = clean(reminder.title)
        guard !reminder.title.isEmpty,
              reminder.repetition != .weekdays || !(reminder.weekdays ?? []).isEmpty else { return }
        if reminder.repetition == .weekdays,
           !reminder.repetition.includes(reminder.scheduled, from: reminder.scheduled,
                                        weekdays: reminder.weekdays ?? [], calendar: .current),
           let next = reminder.repetition.next(after: reminder.scheduled, anchor: reminder.scheduled,
                                              weekdays: reminder.weekdays ?? []) {
            reminder.scheduled = next
        }
        if store.update({ data in
            if let index = data.reminders.firstIndex(where: { $0.id == reminder.id }) {
                if data.reminders[index].scheduled != reminder.scheduled {
                    reminder.snoozedUntil = nil
                    reminder.announced = false
                }
                data.reminders[index] = reminder
            } else { data.reminders.append(reminder) }
        }) { state.route = .reminders }
    }
}

struct ReminderBanner: View {
    let title: String
    var open: () -> Void
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Image(systemName: "bell.badge.fill").foregroundStyle(ember)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reminder due").font(.caption).foregroundStyle(muted)
                        Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }.buttonStyle(.plain).accessibilityLabel("Open reminder: " + title)
            Button(action: dismiss) { Image(systemName: "xmark").padding(6) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss reminder banner")
        }
        .padding(14).foregroundStyle(ivory)
        .background { Glass(radius: 16) }
    }
}
