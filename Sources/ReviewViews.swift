import SwiftUI

enum ReviewDetail: Equatable {
    case completed, carryover, group(String)
}

extension Assistant {
    var review: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let period = reviewPeriod.range(offset: reviewOffset, now: context.date)
            let snapshot = ReviewSnapshot(workspace: store.data, period: period, now: context.date)
            VStack(alignment: .leading, spacing: 12) {
                heading("Review")
                HStack {
                    Picker("Period", selection: $reviewPeriod) {
                        ForEach(ReviewPeriod.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                    Button { reviewOffset -= 1; resetReviewDetail() } label: {
                        Image(systemName: "chevron.left")
                    }.buttonStyle(ActionStyle()).accessibilityLabel("Previous period")
                    Button { reviewOffset += 1; resetReviewDetail() } label: {
                        Image(systemName: "chevron.right")
                    }.buttonStyle(ActionStyle()).accessibilityLabel("Next period").disabled(reviewOffset == 0)
                }
                .onChange(of: reviewPeriod) { _, _ in reviewOffset = 0; resetReviewDetail() }
                Text(periodLabel(period)).font(.caption.weight(.medium)).foregroundStyle(muted)
                if let reviewDetail {
                    reviewDrilldown(reviewDetail, snapshot: snapshot)
                } else {
                    reviewOverview(snapshot)
                }
            }
        }
    }

    func periodLabel(_ period: DateInterval) -> String {
        let first = period.start.formatted(.dateTime.month(.abbreviated).day())
        let last = (Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end)
            .formatted(.dateTime.month(.abbreviated).day().year())
        return first + " – " + last
    }

    func duration(_ seconds: TimeInterval) -> String {
        if seconds > 0 && seconds < 60 { return "<1m" }
        let minutes = Int((seconds + 0.000001) / 60)
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    func resetReviewDetail() {
        reviewDetail = nil
        editingSession = nil
    }

    func reviewOverview(_ snapshot: ReviewSnapshot) -> some View {
        Group {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(duration(snapshot.total)).font(.title2.weight(.semibold)).monospacedDigit()
                    Text("Focused").font(.caption).foregroundStyle(muted)
                }.glassCard()
                Button { reviewDetail = .completed } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(snapshot.finished.count)").font(.title2.weight(.semibold))
                        Label("Tasks finished", systemImage: "chevron.right")
                            .font(.caption).foregroundStyle(muted)
                    }.glassCard()
                }.buttonStyle(.plain)
            }
            let occurrences = store.data.items.filter {
                $0.occurrenceDay.map(snapshot.contains) ?? false
            }.sorted { ($0.occurrenceDay ?? .distantPast) > ($1.occurrenceDay ?? .distantPast) }
            if !occurrences.isEmpty {
                DisclosureGroup("Recurring history") {
                    ForEach(occurrences) { task in
                        Button { edit(task) } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(task.title).fontWeight(.medium)
                                    if let date = task.occurrenceDay {
                                        Text(date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption).foregroundStyle(muted)
                                    }
                                }
                                Spacer()
                                Text(task.outcome?.rawValue ?? (task.completed == nil ? "Pending" : "Completed"))
                                    .font(.caption.weight(.semibold)).foregroundStyle(ember)
                            }.padding(.vertical, 5)
                        }.buttonStyle(.plain)
                    }
                }.glassCard()
            }
            let groups = Dictionary(grouping: snapshot.sessions, by: snapshot.group)
            if !groups.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Where your focus went").font(.headline)
                    ForEach(groups.keys.sorted(), id: \.self) { name in
                        let total = groups[name, default: []].reduce(0) { $0 + snapshot.time($1) }
                        Button { reviewDetail = .group(name) } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(name)
                                    Spacer()
                                    Text(duration(total)).foregroundStyle(muted)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(ember)
                                }
                                ProgressView(value: total, total: max(1, snapshot.total)).tint(ember)
                            }
                        }.buttonStyle(.plain)
                    }
                }.glassCard()
            }
            if !store.data.objectives.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("Learning pace").font(.headline)
                    ForEach(store.data.objectives.filter { $0.start <= snapshot.end }) { goal in
                        let actual = goal.entries.filter { snapshot.contains($0.date) }.reduce(0) { $0 + $1.units }
                        let target = goal.expected(at: snapshot.end).map { end in
                            max(0, end - (goal.expected(at: snapshot.period.start) ?? 0))
                        }
                        Button { selectedObjective = goal.id; state.route = .learning } label: {
                            HStack {
                                Text(goal.title)
                                Spacer()
                                Text(target.map { "\(actual) / \($0) \(goal.unit)" } ?? "\(actual) \(goal.unit)")
                                    .foregroundStyle(muted)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(ember)
                            }
                        }.buttonStyle(.plain)
                    }
                }.glassCard()
            }
            Button { reviewDetail = .carryover } label: {
                HStack {
                    Label("\(snapshot.carryover.count) carryover tasks", systemImage: "arrow.turn.down.right")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(ember)
                }.glassCard()
            }.buttonStyle(.plain)
        }
    }

    func reviewDrilldown(_ detail: ReviewDetail, snapshot: ReviewSnapshot) -> some View {
        Group {
            Button("Back to overview") { resetReviewDetail() }.buttonStyle(ActionStyle())
            switch detail {
            case .completed:
                Text("Completed tasks").font(.headline)
                if snapshot.finished.isEmpty { Text("No tasks finished in this period.").foregroundStyle(muted) }
                ForEach(snapshot.finished) { item in
                    row(item)
                }
            case .carryover:
                Text("Carryover").font(.headline)
                if snapshot.carryover.isEmpty { Text("No carryover in this period.").foregroundStyle(muted) }
                ForEach(snapshot.carryover) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        row(item, startable: store.data.eligible(item, at: .now))
                        if item.completed == nil {
                            Button("Reschedule") { edit(item) }.buttonStyle(ActionStyle())
                        }
                    }
                }
            case .group(let name):
                Text(name + " sessions").font(.headline)
                ForEach(snapshot.sessions.filter { snapshot.group(for: $0) == name }.reversed(),
                        id: \.started) { focus in
                    sessionCard(focus, snapshot: snapshot)
                }
            }
        }
    }

    func sessionCard(_ focus: Focus, snapshot: ReviewSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            let title = store.data.items.first(where: { $0.id == focus.item })?.title ?? "Focus session"
            Text(title).font(.headline)
            Text(focus.started.formatted(date: .abbreviated, time: .shortened) +
                 " · " + duration(snapshot.time(focus)) + " in period")
                .font(.caption).foregroundStyle(muted)
            if editingSession == focus.started {
                HStack {
                    TextField("Total minutes", text: $correction).textFieldStyle(.roundedBorder)
                    Button("Save time") { correctSession(focus) }.buttonStyle(ActionStyle(primary: true))
                        .disabled(validCorrection == nil)
                    Button("Cancel") { editingSession = nil }.buttonStyle(ActionStyle())
                }
            } else if focus.ended != nil {
                Button("Correct time") {
                    correction = String(format: "%.1f", (focus.correctedDuration ?? focus.accrued) / 60)
                    editingSession = focus.started
                }.buttonStyle(ActionStyle())
            }
        }.glassCard()
    }

    var validCorrection: Double? {
        guard let minutes = Double(clean(correction)), minutes.isFinite, (0...100_000).contains(minutes)
        else { return nil }
        return minutes * 60
    }

    func correctSession(_ focus: Focus) {
        guard let duration = validCorrection else { return }
        if store.update({ data in
            guard let index = data.history.firstIndex(where: {
                $0.started == focus.started && $0.item == focus.item
            }) else { return }
            data.history[index].correctedDuration = duration
        }) { editingSession = nil }
    }
}
