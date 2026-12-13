import SwiftUI

struct RepeatPicker: View {
    @Binding var repetition: ReminderRepeat
    @Binding var weekdays: Set<Int>
    var anchor: Date
    var allowsOnce = true

    var body: some View {
        Picker("Repeat", selection: $repetition) {
            ForEach(ReminderRepeat.allCases.filter { allowsOnce || $0 != .once }, id: \.self) {
                Text($0.rawValue).tag($0)
            }
        }
        if repetition == .weekdays {
            let calendar = Calendar.current
            let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
            HStack(spacing: 4) {
                ForEach(days, id: \.self) { day in
                    Button {
                        if weekdays.contains(day) { weekdays.remove(day) }
                        else { weekdays.insert(day) }
                    } label: {
                        Text(calendar.veryShortStandaloneWeekdaySymbols[day - 1])
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(weekdays.contains(day) ? ember.opacity(0.26) : .white.opacity(0.06),
                                        in: .rect(cornerRadius: 7))
                    }.buttonStyle(.plain)
                        .accessibilityLabel(calendar.weekdaySymbols[day - 1])
                        .accessibilityAddTraits(weekdays.contains(day) ? .isSelected : [])
                }
            }
            if weekdays.isEmpty { Text("Select at least one weekday.").font(.caption).foregroundStyle(ember) }
        }
        if repetition != .once {
            let reference = max(Date.now, anchor.addingTimeInterval(-1))
            if let next = repetition.next(after: reference, anchor: anchor, weekdays: weekdays) {
                Label(next.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                    .font(.caption).foregroundStyle(muted).accessibilityLabel("Next scheduled date " + next.formatted())
            }
        }
    }
}

extension Assistant {
    func minuteBinding(_ minute: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minute.wrappedValue / 60,
                                  minute: minute.wrappedValue % 60, second: 0, of: .now) ?? .now
        } set: { value in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: value)
            minute.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    }

    var defaultReminderTime: Binding<Date> {
        minuteBinding(Binding(get: { store.data.defaultReminderMinute },
                              set: { minute in store.update { $0.setDefaultReminderTime(minute) } }))
    }

    var seriesEditor: some View {
        Group {
            heading("Recurring task", seriesDraft.template.title)
            VStack(alignment: .leading, spacing: 12) {
                DatePicker("Starts", selection: $seriesDraft.anchor, displayedComponents: .date)
                    .disabled(seriesDraft.generatedThrough != nil)
                RepeatPicker(repetition: $seriesDraft.repetition, weekdays: $seriesDraft.weekdays,
                             anchor: seriesDraft.clock(on: seriesDraft.anchor,
                                                      defaultMinute: store.data.defaultReminderMinute,
                                                      calendar: .current), allowsOnce: false)
                Picker("If missed", selection: $seriesDraft.policy) {
                    ForEach(MissedPolicy.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("Custom reminder time", isOn: Binding(get: { seriesDraft.customMinute != nil },
                    set: { seriesDraft.customMinute = $0 ? store.data.defaultReminderMinute : nil }))
                if seriesDraft.customMinute != nil {
                    DatePicker("Remind at", selection: minuteBinding(Binding(
                        get: { seriesDraft.customMinute ?? store.data.defaultReminderMinute },
                        set: { seriesDraft.customMinute = $0 })), displayedComponents: .hourAndMinute)
                } else {
                    LabeledContent("Remind at", value: defaultReminderTime.wrappedValue.formatted(date: .omitted,
                                                                                                   time: .shortened))
                    Text("Uses the default from Settings.").font(.caption).foregroundStyle(muted)
                }
            }.glassCard()
            HStack {
                Button("Save schedule") {
                    var rule = seriesDraft
                    rule.template.title = clean(rule.template.title)
                    rule.template.deadline = nil
                    rule.template.inbox = false
                    guard !rule.template.title.isEmpty else { return }
                    if store.update({ workspace in
                        if let index = workspace.series.firstIndex(where: { $0.id == rule.id }) {
                            workspace.series[index] = rule
                            workspace.updateReminderTimes(for: rule)
                        } else {
                            workspace.series.append(rule)
                        }
                        workspace.reconcileSeries(at: .now)
                    }) { state.route = previous == .next ? .library : previous }
                }.buttonStyle(ActionStyle(primary: true))
                    .disabled(seriesDraft.repetition == .weekdays && seriesDraft.weekdays.isEmpty)
                Button("Cancel") {
                    state.route = store.data.series.contains(where: { $0.id == seriesDraft.id }) ? previous : .task
                }.buttonStyle(ActionStyle())
            }
        }
    }

    func seriesSummary(_ rule: TaskSeries, task: WorkItem) -> some View {
        let reference = max(Date.now, rule.clock(on: rule.anchor, defaultMinute: store.data.defaultReminderMinute,
                                                calendar: .current).addingTimeInterval(-1))
        let anchor = rule.clock(on: rule.anchor, defaultMinute: store.data.defaultReminderMinute, calendar: .current)
        return VStack(alignment: .leading, spacing: 8) {
            Label(rule.repetition.rawValue, systemImage: "repeat").font(.headline)
            if let day = task.occurrenceDay { Text("Occurrence · " + day.formatted(date: .abbreviated, time: .omitted)) }
            if let due = task.deadline { Text("Due · " + due.formatted(date: .abbreviated, time: .shortened)) }
            Text(rule.policy.rawValue)
            if let next = rule.repetition.next(after: reference, anchor: anchor, weekdays: rule.weekdays) {
                Text("Next · " + next.formatted(date: .abbreviated, time: .shortened))
            }
        }.font(.caption).glassCard()
    }

    @ViewBuilder var recurringSchedules: some View {
        if !store.data.series.isEmpty {
            DisclosureGroup("Recurring schedules") {
                ForEach(store.data.series) { rule in
                    Button {
                        previous = .library
                        seriesDraft = rule
                        state.route = .series
                    } label: {
                        HStack {
                            Label(rule.template.title, systemImage: "repeat")
                            Spacer()
                            Text(rule.repetition.rawValue).foregroundStyle(muted)
                        }
                    }.buttonStyle(ActionStyle())
                }
            }.glassCard()
        }
    }
}
