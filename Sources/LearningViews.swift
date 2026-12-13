import SwiftUI

extension Assistant {
    var learning: some View {
        Group {
            if let id = selectedObjective, let goal = store.data.objectives.first(where: { $0.id == id }) {
                Button("All objectives") { selectedObjective = nil }.buttonStyle(ActionStyle())
                heading(goal.title, goal.pace)
                goalProgress(goal)
                HStack {
                    Button("Add lesson or task") { edit(WorkItem(title: "", objective: goal.id)) }
                        .buttonStyle(ActionStyle(primary: true))
                    Button("Suggest lessons with AI") { lessonLoading = true; lessonRequest = UUID() }
                        .buttonStyle(ActionStyle()).disabled(lessonLoading)
                }
                lessonIdeas(for: goal)
                Text("Lessons and tasks").font(.headline)
                let tasks = store.data.items.filter { $0.objective == goal.id && $0.parent == nil && $0.outcome == nil }
                if tasks.isEmpty { Text("Add the first lesson or practice task.").foregroundStyle(muted) }
                ForEach(tasks.filter { $0.completed == nil }) { work in
                    row(work, startable: store.data.eligible(work, at: .now))
                }
                let completed = tasks.filter { $0.completed != nil }
                if !completed.isEmpty {
                    DisclosureGroup("Completed (\(completed.count))") {
                        ForEach(completed) { work in row(work) }
                    }.glassCard()
                }
                DisclosureGroup("Log work done elsewhere") {
                    HStack {
                        Stepper("\(learningUnits) " + goal.unit, value: $learningUnits, in: 1...1000)
                        Button("Log progress") { logProgress(goal) }.buttonStyle(ActionStyle())
                    }.padding(.top, 8)
                }.glassCard()
                Button("Edit objective") { editObjective(goal) }.buttonStyle(ActionStyle())
            } else {
                Button("Library") { state.route = .library }.buttonStyle(ActionStyle())
                heading("Learning objectives")
                Button("New objective") { editObjective(LearningObjective()) }
                    .buttonStyle(ActionStyle(primary: true))
                if store.data.objectives.isEmpty {
                    Text("Set a target and choose your first learning step.").foregroundStyle(muted).glassCard()
                }
                ForEach(store.data.objectives) { goal in
                    Button {
                        selectedObjective = goal.id
                        learningUnits = 1
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(goal.title).font(.headline)
                            goalProgress(goal)
                        }.glassCard()
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    func goalProgress(_ goal: LearningObjective) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: Double(min(goal.completed, goal.target)), total: Double(goal.target))
                .tint(ember)
            Text("\(goal.completed) of \(goal.target) \(goal.unit) · " + goal.pace)
                .font(.caption).foregroundStyle(muted)
            if let expected = goal.expected(at: .now) {
                Text("Expected by today: \(expected) \(goal.unit)").font(.caption).foregroundStyle(muted)
            }
        }
    }

    func editObjective(_ goal: LearningObjective) {
        objective = goal
        nextLearningAction = ""
        state.route = .learningEditor
    }

    func resetLessonSuggestions() {
        lessonRequest = nil
        lessonLoading = false
        lessonSuggestions = []
        selectedLessons = []
        lessonStatus = nil
    }

    func lessonIdeas(for goal: LearningObjective) -> some View {
        Group {
            if lessonLoading {
                ProgressView("Asking OpenRouter for lessons…").controlSize(.small)
            }
            if let lessonStatus {
                Text(lessonStatus).font(.caption).foregroundStyle(muted)
            }
            if !lessonSuggestions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Suggested lessons and tasks").font(.headline)
                    ForEach(lessonSuggestions, id: \.self) { title in
                        Toggle(title, isOn: Binding(get: { selectedLessons.contains(title) },
                                                    set: { checked in
                            if checked { selectedLessons.insert(title) }
                            else { selectedLessons.remove(title) }
                        })).toggleStyle(.checkbox)
                    }
                    HStack {
                        Button("Add selected (\(selectedLessons.count))") { addSuggestedLessons(to: goal.id) }
                            .buttonStyle(ActionStyle(primary: true)).disabled(selectedLessons.isEmpty)
                        Button("Dismiss") { resetLessonSuggestions() }.buttonStyle(ActionStyle())
                    }
                }.glassCard()
            }
        }
    }

    @MainActor func loadLessonSuggestions(_ id: UUID) async {
        guard state.route == .learning, let goal = store.data.objectives.first(where: { $0.id == selectedObjective })
        else { lessonLoading = false; return }
        lessonStatus = nil
        do {
            let suggestions = try await requestSuggestions(.lessons(title: goal.title, unit: goal.unit))
            guard !Task.isCancelled, lessonRequest == id, selectedObjective == goal.id else { return }
            let existing = Set(store.data.items.filter { $0.objective == goal.id }.map { $0.title.lowercased() })
            lessonSuggestions = suggestions.filter { !existing.contains($0.lowercased()) }
            selectedLessons = Set(lessonSuggestions)
            if lessonSuggestions.isEmpty { lessonStatus = "Those lessons are already on your list." }
        } catch {
            guard !Task.isCancelled, lessonRequest == id, selectedObjective == goal.id else { return }
            lessonStatus = (error as? SuggestionError)?.message ??
                "Couldn’t reach OpenRouter. You can still add lessons yourself."
        }
        lessonLoading = false
    }

    func addSuggestedLessons(to goal: UUID) {
        let titles = lessonSuggestions.filter { selectedLessons.contains($0) }
        if store.update({ data in
            guard data.objectives.contains(where: { $0.id == goal }) else { return }
            let existing = Set(data.items.filter { $0.objective == goal }.map { $0.title.lowercased() })
            data.items += titles.filter { !existing.contains($0.lowercased()) }.map {
                WorkItem(title: $0, objective: goal)
            }
        }) { resetLessonSuggestions() }
    }

    var learningEditor: some View {
        Group {
            heading(selectedObjective == nil ? "New objective" : "Edit objective")
            VStack(alignment: .leading, spacing: 12) {
                TextField("Objective name", text: $objective.title).textFieldStyle(.roundedBorder)
                TextField("Unit, such as lessons", text: $objective.unit).textFieldStyle(.roundedBorder)
                Stepper("Target: \(objective.target)", value: $objective.target, in: 1...10000)
                DatePicker("Start date", selection: $objective.start, displayedComponents: .date)
                Toggle("Target date", isOn: Binding(get: { objective.deadline != nil },
                                                    set: { objective.deadline = $0 ? defaultGoalDeadline : nil }))
                if objective.deadline != nil {
                    DatePicker("Target date", selection: Binding(get: { objective.deadline ?? defaultGoalDeadline },
                                                                  set: { objective.deadline = $0 }),
                               in: objective.start..., displayedComponents: .date)
                }
                if selectedObjective == nil {
                    TextField("First lesson or task (optional)", text: $nextLearningAction)
                        .textFieldStyle(.roundedBorder)
                }
            }.glassCard()
            HStack {
                Button("Save objective", action: saveObjective).buttonStyle(ActionStyle(primary: true))
                    .disabled(clean(objective.title).isEmpty || clean(objective.unit).isEmpty ||
                              (objective.deadline.map { $0 < objective.start } ?? false))
                Button("Cancel") { state.route = .learning }.buttonStyle(ActionStyle())
            }
        }
    }

    var defaultGoalDeadline: Date {
        Calendar.current.date(byAdding: .day, value: 42, to: objective.start) ?? objective.start
    }

    func saveObjective() {
        objective.title = clean(objective.title)
        objective.unit = clean(objective.unit)
        guard !objective.title.isEmpty, !objective.unit.isEmpty else { return }
        let next = clean(nextLearningAction)
        if store.update({ data in
            if let index = data.objectives.firstIndex(where: { $0.id == objective.id }) {
                objective.entries = data.objectives[index].entries
                data.objectives[index] = objective
            } else {
                data.objectives.append(objective)
                if !next.isEmpty { data.items.append(WorkItem(title: next, objective: objective.id)) }
            }
        }) {
            selectedObjective = objective.id
            state.route = .learning
        }
    }

    func logProgress(_ goal: LearningObjective) {
        if store.update({ data in
            guard let index = data.objectives.firstIndex(where: { $0.id == goal.id }) else { return }
            data.objectives[index].entries.append(LearningEntry(units: learningUnits))
        }) { learningUnits = 1 }
    }
}
