import SwiftUI

struct StepDraft: Identifiable {
    let id = UUID()
    var title: String
    var minutes: Int
    var selected = true
}

extension Assistant {
    func checklist(_ parent: WorkItem) -> some View {
        let children = store.data.items.filter { $0.parent == parent.id }
        let done = children.filter { $0.completed != nil }.count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Subtasks").font(.headline)
                Spacer()
                Text("\(done)/\(children.count) done · \(duration(store.data.taskTime(parent.id)))")
                    .font(.caption.monospacedDigit()).foregroundStyle(muted)
            }
            if !children.isEmpty {
                ProgressView(value: Double(done), total: Double(children.count)).tint(ember)
                ForEach(children) { child in
                    row(child, startable: store.data.eligible(child, at: .now))
                }
            }
            if parent.completed == nil && parent.outcome == nil {
                TextField("Add a subtask", text: $manualSubtask)
                    .textFieldStyle(.roundedBorder).onSubmit { addSubtask(to: parent) }
                HStack {
                    Button("Add subtask") { addSubtask(to: parent) }.buttonStyle(ActionStyle())
                        .disabled(clean(manualSubtask).isEmpty)
                    if store.data.eligible(parent, at: .now) {
                        Button("Suggest steps") {
                            selectedStepTask = parent.id
                            state.route = .next
                        }.buttonStyle(ActionStyle())
                    }
                    if store.data.eligible(parent, at: .now) {
                        Button("Start task") { start(parent.id) }.buttonStyle(ActionStyle(primary: true))
                    }
                }
            }
        }.glassCard()
    }

    func addSubtask(to parent: WorkItem) {
        let title = clean(manualSubtask)
        guard !title.isEmpty, parent.completed == nil, parent.outcome == nil else { return }
        let step = WorkItem(title: title, project: parent.project, parent: parent.id,
                            objective: parent.objective)
        if store.update({ $0.items.append(step) }) { manualSubtask = "" }
    }

    func finish(_ work: WorkItem, fromFocus: Bool = false) {
        guard store.update({ $0.complete(work.id) }) else { return }
        if fromFocus { state.route = .next }
        guard let parent = work.parent,
              store.data.items.first(where: { $0.id == parent })?.completed == nil,
              store.data.items.filter({ $0.parent == parent }).allSatisfy({ $0.completed != nil }) else { return }
        completionParent = parent
    }

    @ViewBuilder var completionActions: some View {
        if let id = completionParent,
           let parent = store.data.items.first(where: { $0.id == id && $0.completed == nil }) {
            VStack(alignment: .leading, spacing: 8) {
                Label("All steps complete", systemImage: "checkmark.circle.fill").foregroundStyle(ember)
                Text(parent.title).font(.headline)
                HStack {
                    Button("Complete task") {
                        if store.update({ $0.complete(id) }) { completionParent = nil }
                    }.buttonStyle(ActionStyle(primary: true))
                    Button("Add another step") {
                        completionParent = nil
                        edit(parent)
                    }.buttonStyle(ActionStyle())
                    Button { completionParent = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(ActionStyle()).accessibilityLabel("Close completion prompt")
                }
            }.glassCard()
        }
    }

    func saveSteps(_ parent: WorkItem, startID: UUID? = nil, manual: Bool = false) {
        let chosen = manual ? [StepDraft(title: clean(draft), minutes: stepMinutes)].filter { !$0.title.isEmpty } :
            suggestions.filter { $0.selected && !clean($0.title).isEmpty }
        guard !chosen.isEmpty,
              store.data.items.contains(where: { $0.id == parent.id && $0.completed == nil && $0.outcome == nil }),
              startID == nil || chosen.contains(where: { $0.id == startID }) else { return }
        let steps = chosen.map {
            WorkItem(id: $0.id, title: clean($0.title), project: parent.project, parent: parent.id,
                     minutes: $0.minutes, objective: parent.objective)
        }
        if store.update({ workspace in
            let known = Set(workspace.items.map(\.id))
            workspace.items.append(contentsOf: steps.filter { !known.contains($0.id) })
            if let target = manual ? steps.first?.id : startID { workspace.start(target) }
        }) {
            suggestions = []
            draft = ""
            selectedStepTask = nil
            if startID != nil || manual { showFocus() }
            else { edit(parent) }
        }
    }
}
