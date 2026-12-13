import SwiftUI
import ServiceManagement

enum Route { case hidden, series, next, focus, library, inbox, task, project, settings, reminders, reminderEditor, learning, learningEditor, review }

final class PanelState: ObservableObject {
    @Published var route: Route = .hidden
    @Published var visit = UUID()
}

struct StepRequest: Equatable {
    let visit: UUID
    let item: WorkItem.ID?
    let title: String?
    let minutes: Int?
    let attempt: UUID
}

struct Assistant: View {
    @ObservedObject var store: WorkStore
    @ObservedObject var state: PanelState
    var close: () -> Void
    var reposition: () -> Void
    @AppStorage("availableMinutes") var time = 0
    @FocusState var titleFocused: Bool
    @State var rotated = 0
    @State var switching = false
    @State var item = WorkItem(title: "")
    @State var project = Project(name: "")
    @State var previous = Route.next
    @State var draft = ""
    @State var suggestions: [StepDraft] = []
    @State var chosenStep: UUID?
    @State var manualSubtask = ""
    @State var completionParent: UUID?
    @State var seriesDraft = TaskSeries()
    @State var pendingFocus: UUID?
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var selectedStepTask: UUID?
    @State var stepAttempt = UUID()
    @State var previousStepRequest: StepRequest?
    @State var status: String?
    @State var key = ""
    @State var settingsMessage = ""
    @State var authorizingKey = false
    @State var selectedProject: UUID?
    @State var reminder = Reminder()
    @State var objective = LearningObjective()
    @State var selectedObjective: UUID?
    @State var nextLearningAction = ""
    @State var learningUnits = 1
    @State var lessonSuggestions: [String] = []
    @State var selectedLessons: Set<String> = []
    @State var lessonStatus: String?
    @State var lessonRequest: UUID?
    @State var lessonLoading = false
    @State var reviewPeriod = ReviewPeriod.week
    @State var reviewOffset = 0
    @State var reviewDetail: ReviewDetail?
    @State var editingSession: Date?
    @State var correction = ""
    @AppStorage("rightEdge") var rightEdge = false
    @AppStorage("fullScreen") var fullScreen = false
    @AppStorage("edgeHeight") var edgeHeight = 0.28
    @State var login = SMAppService.mainApp.status == .enabled

    var ranked: [WorkItem] { store.data.ranked(at: .now).filter { !switching || $0.id != store.data.focus?.item } }
    var fitting: [WorkItem] { ranked.filter { time == 0 || ($0.minutes.map { $0 <= time } ?? true) } }
    var stepParent: WorkItem? {
        if let id = selectedStepTask, let task = ranked.first(where: { $0.id == id }) { return task }
        guard time > 0 else { return nil }
        if fitting.isEmpty { return ranked.first }
        guard let urgent = ranked.first(where: {
            $0.parent == nil && ($0.deadline ?? .distantFuture) <= .now.addingTimeInterval(86400)
                && ($0.minutes ?? 0) > time
        }), !fitting.contains(where: { store.data.descendants(of: urgent.id).contains($0.id) })
        else { return nil }
        return urgent
    }
    var stepMinutes: Int { time == 0 ? 15 : time }
    var request: StepRequest {
        let parent = state.route == .next ? stepParent : nil
        return StepRequest(visit: state.visit, item: parent?.id, title: parent?.title,
                           minutes: parent == nil ? nil : stepMinutes, attempt: stepAttempt)
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            if let error = store.error {
                Text(error).font(.caption).foregroundStyle(ember)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    completionActions
                    switch state.route {
                    case .series: seriesEditor
                    case .next: next
                    case .focus: focus
                    case .library: library
                    case .inbox: inbox
                    case .task: taskEditor
                    case .project: projectEditor
                    case .settings: settings
                    case .reminders: reminders
                    case .reminderEditor: reminderEditor
                    case .learning: learning
                    case .learningEditor: learningEditor
                    case .review: review
                    case .hidden: EmptyView()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.defaultScrollAnchor(.top)
                .defaultScrollAnchor(.top, for: .sizeChanges)
            footer
        }
        .padding(18)
        .foregroundStyle(ivory)
        .background { Glass() }
        .preferredColorScheme(.dark)
        .confirmationDialog("Switch focus?", isPresented: Binding(
            get: { pendingFocus != nil }, set: { if !$0 { pendingFocus = nil } }
        )) {
            Button("Switch task") {
                if let target = pendingFocus { beginFocus(target) }
                pendingFocus = nil
            }
            Button("Keep focusing", role: .cancel) { pendingFocus = nil }
        } message: {
            Text("Wisteria will save your current session before starting the next one.")
        }
        .task(id: request) {
            await loadSuggestion(request)
        }
        .task(id: lessonRequest) {
            if let id = lessonRequest { await loadLessonSuggestions(id) }
        }
        .onChange(of: selectedObjective) { _, _ in resetLessonSuggestions() }
        .onChange(of: state.route) { _, route in
            if route != .learning { lessonRequest = nil; lessonLoading = false }
            if route != .next { selectedStepTask = nil }
        }
        .onChange(of: state.visit) { _, _ in
            rotated = 0
            switching = false
            key = ""
            settingsMessage = ""
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "flame.fill").foregroundStyle(ember).font(.system(size: 15))
            Text("Wisteria").font(.system(size: 13, weight: .semibold)).foregroundStyle(ivory)
            Spacer()
            Button {
                let goal = state.route == .learning ? selectedObjective : nil
                edit(WorkItem(title: "", project: state.route == .library ? selectedProject : nil,
                              inbox: state.route != .library && goal == nil, objective: goal))
            } label: {
                Label("Add", systemImage: "plus").font(.system(size: 12, weight: .semibold))
            }.buttonStyle(.plain).foregroundStyle(ember)
            Button(action: close) { Image(systemName: "xmark").padding(7) }
                .buttonStyle(.plain).accessibilityLabel("Close panel").foregroundStyle(muted)
        }.padding(.bottom, 4)
    }

    var footer: some View {
        VStack(spacing: 8) {
            Divider()
            HStack(spacing: 3) {
                nav("Up next", "square.stack", .next)
                nav("Library", "books.vertical", .library)
                nav("Inbox", "tray", .inbox)
                nav("Reminders", "bell", .reminders)
                nav("Review", "chart.bar", .review)
                if store.data.focus != nil { nav("Focus", "timer", .focus) }
                nav("Settings", "gearshape", .settings)
            }
        }
    }

    func nav(_ title: String, _ icon: String, _ route: Route) -> some View {
        Button {
            switching = false
            state.route = route
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 14))
                    .overlay(alignment: .topTrailing) {
                        if route == .reminders, !store.dueReminders.isEmpty {
                            Circle().fill(ember).frame(width: 5, height: 5).offset(x: 4, y: -2)
                        }
                    }
                Text(title).font(.system(size: 10, weight: .medium))
            }.frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(state.route == route ? ember.opacity(0.16) : .clear,
                            in: .rect(cornerRadius: 9))
                .foregroundStyle(state.route == route ? ember : muted)
        }.buttonStyle(.plain)
    }

    func heading(_ title: String, _ subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 32, weight: .semibold))
            if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(muted) }
        }
    }

    @ViewBuilder var next: some View {
        heading(switching ? "Switch task" : "Up next")
        Picker("Time available", selection: $time) {
            Text("Any").tag(0)
            ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\($0)m").tag($0) }
        }.pickerStyle(.segmented).onChange(of: time) { _, _ in rotated = 0 }
        if let best = fitting.isEmpty ? nil : fitting[rotated % fitting.count] {
            VStack(alignment: .leading, spacing: 10) {
                Text(stepParent == nil ? category(best).uppercased() : "START A TASK THAT FITS")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(1.4).foregroundStyle(ember)
                Text(best.title).font(.system(size: 26, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail(best)).font(.system(size: 12)).foregroundStyle(muted)
                Text(reason(best)).font(.system(size: 12)).foregroundStyle(muted)
                HStack {
                    Button { start(best.id) } label: { Label("Start working", systemImage: "play.fill") }
                        .buttonStyle(ActionStyle(primary: true))
                    if fitting.count > 1 {
                        Button("Something else") { rotated += 1 }.buttonStyle(ActionStyle())
                    }
                }
                Button("Suggest smaller steps") { selectedStepTask = best.id }
                    .buttonStyle(.plain).font(.callout.weight(.semibold)).foregroundStyle(ember)
            }.glassCard()
            if stepParent == nil {
                ForEach(Array(fitting.filter { $0.id != best.id }.prefix(2))) { row($0, startable: true) }
            }
        } else if stepParent == nil {
            VStack(alignment: .leading, spacing: 10) {
                Text(store.data.items.isEmpty ? "What’s one thing to do?" : "Nothing ready to start")
                    .font(.title3.weight(.semibold))
                Text(store.data.items.isEmpty ? "Add a task to get your first suggestion." :
                        "Add a task or check your Inbox and Library.")
                    .font(.callout).foregroundStyle(muted)
                Button("Add a task") { edit(WorkItem(title: "")) }.buttonStyle(ActionStyle(primary: true))
            }.glassCard()
        }
        if let parent = stepParent { smallerStep(parent) }
    }

    func smallerStep(_ parent: WorkItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Work on a smaller step", systemImage: "sparkles")
                .font(.caption.weight(.semibold)).foregroundStyle(ember)
            Text(parent.title).font(.title2.weight(.semibold))
            if let status { Text(status).font(.caption).foregroundStyle(muted) }
            let selected = suggestions.filter { $0.selected && !clean($0.title).isEmpty }
            let startID = selected.first(where: { $0.id == chosenStep })?.id ?? selected.first?.id
            ForEach($suggestions) { $step in
                HStack {
                    Toggle(isOn: $step.selected) { Text("Keep " + step.title) }
                        .labelsHidden().toggleStyle(.checkbox)
                    TextField("Step title", text: $step.title).textFieldStyle(.roundedBorder)
                    Stepper(value: $step.minutes, in: 1...180) {
                        Text("\(step.minutes)m").monospacedDigit()
                    }.fixedSize()
                    Button { chosenStep = step.id } label: {
                        Image(systemName: startID == step.id ? "play.circle.fill" : "play.circle")
                    }.buttonStyle(.plain).foregroundStyle(ember)
                        .disabled(!step.selected).accessibilityLabel("Start with " + step.title)
                }
            }
            if !suggestions.isEmpty {
                HStack {
                    Button("Accept \(selected.count)") { saveSteps(parent) }
                        .buttonStyle(ActionStyle()).disabled(selected.isEmpty)
                    Button("Accept & start") { if let startID { saveSteps(parent, startID: startID) } }
                        .buttonStyle(ActionStyle(primary: true)).disabled(startID == nil)
                }
            }
            HStack {
                TextField("Write your own step", text: $draft).textFieldStyle(.roundedBorder)
                    .onSubmit { saveSteps(parent, manual: true) }
                Button("Start step") { saveSteps(parent, manual: true) }
                    .buttonStyle(ActionStyle()).disabled(clean(draft).isEmpty)
            }
            HStack {
                Button("Try AI again") { stepAttempt = UUID() }.buttonStyle(ActionStyle())
                    .disabled(status == "Finding smaller steps…")
                if selectedStepTask != nil {
                    Button("Close suggestions") { selectedStepTask = nil }.buttonStyle(ActionStyle())
                }
            }
        }.glassCard()
    }

    @MainActor func loadSuggestion(_ query: StepRequest) async {
        if previousStepRequest?.visit != query.visit || previousStepRequest?.item != query.item ||
            previousStepRequest?.minutes != query.minutes || previousStepRequest?.title != query.title {
            draft = ""
        }
        previousStepRequest = query
        suggestions = []
        status = nil
        guard let title = query.title, let minutes = query.minutes else { return }
        status = "Finding smaller steps…"
        do {
            let result = try await requestSuggestions(.smallerSteps(title: title, minutes: minutes))
            guard !Task.isCancelled, request == query else { return }
            suggestions = result.map { StepDraft(title: $0, minutes: minutes) }
            chosenStep = suggestions.first?.id
            status = nil
        } catch {
            guard !Task.isCancelled, request == query else { return }
            status = (error as? SuggestionError)?.message ??
                "Couldn’t reach OpenRouter. You can write your own step."
        }
    }

    @ViewBuilder var focus: some View {
        heading("Focus session")
        if let running = store.data.focus,
           let target = store.data.items.first(where: { $0.id == running.item }) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 8) {
                    Text(running.runningSince == nil ? "PAUSED" : "IN FOCUS")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.4).foregroundStyle(ember)
                    Text(clockLabel(running.elapsed(at: context.date)))
                        .font(.system(size: 56, weight: .light, design: .monospaced))
                    Text(target.title).font(.title3.weight(.semibold))
                    if let parent = store.data.items.first(where: { $0.id == target.parent }) {
                        Text(parent.title).font(.callout).foregroundStyle(muted)
                    }
                    HStack {
                        Button(running.runningSince == nil ? "Resume" : "Pause") {
                            store.update {
                                if running.runningSince == nil { $0.focus?.runningSince = .now }
                                else { $0.focus?.pause(at: .now) }
                            }
                        }.buttonStyle(ActionStyle())
                        Button("Switch task") { switching = true; state.route = .next }
                            .buttonStyle(ActionStyle())
                        Button("Finish task") {
                            finish(target, fromFocus: true)
                        }.buttonStyle(ActionStyle(primary: true))
                    }
                }.glassCard()
            }
            Button("End session") {
                if store.update({ $0.stop() }) { state.route = .next }
            }.buttonStyle(ActionStyle())
        }
    }

    func start(_ id: UUID) {
        if let active = store.data.focus, active.item != id, !switching { pendingFocus = id }
        else { beginFocus(id) }
    }

    func beginFocus(_ id: UUID) {
        guard store.update({ $0.start(id) }), store.data.focus?.item == id else { return }
        showFocus()
    }

    func showFocus() {
        switching = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { state.route = .focus }
    }

    func category(_ work: WorkItem) -> String {
        if let id = work.objective, let goal = store.data.objectives.first(where: { $0.id == id }) {
            return goal.title
        }
        return work.project.flatMap { id in store.data.projects.first(where: { $0.id == id })?.name } ?? "Standalone"
    }

    func detail(_ work: WorkItem) -> String {
        let parent = store.data.items.first(where: { $0.id == work.parent })
        return [parent?.title, work.deadline.map { "Due " + $0.formatted(.dateTime.month(.abbreviated).day()) },
         work.minutes.map { "\($0) min" } ?? "Time unknown"]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    func reason(_ work: WorkItem) -> String {
        if work.pinned { return "Pinned in Up next." }
        if store.data.learningGap(work, at: .now) > 0 { return "Your learning goal is behind pace." }
        if let deadline = work.deadline, deadline <= .now.addingTimeInterval(86400) {
            return deadline < .now ? "This task is overdue." : "This task is due soon."
        }
        if store.data.recentTask(work.id) { return "Continue where you left off." }
        if time > 0, work.minutes != nil { return "Fits your \(time) minutes." }
        return "An unfinished task you can start now."
    }

    func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Assistant {
    var library: some View {
        Group {
            if let id = selectedProject, let current = store.data.projects.first(where: { $0.id == id }) {
                Button("All projects") { selectedProject = nil }.buttonStyle(ActionStyle())
                heading(current.name, current.status.rawValue)
                HStack {
                    Button("Add task") { edit(WorkItem(title: "", project: id)) }
                        .buttonStyle(ActionStyle(primary: true))
                    Button("Edit project") { project = current; state.route = .project }
                        .buttonStyle(ActionStyle())
                }
                ForEach(store.data.items.filter { $0.project == id && !$0.inbox && $0.parent == nil && $0.outcome == nil }) { row($0, ordered: true) }
            } else {
                heading("Library")
                recurringSchedules
                Button { selectedObjective = nil; state.route = .learning } label: {
                    Label("Learning objectives", systemImage: "graduationcap")
                }.buttonStyle(ActionStyle())
                Button("New project") { project = Project(name: ""); state.route = .project }
                    .buttonStyle(ActionStyle(primary: true))
                ForEach(ProjectStatus.allCases, id: \.self) { status in
                    let projects = store.data.projects.filter { $0.status == status }
                    if !projects.isEmpty {
                        Text(status.rawValue).font(.caption.weight(.semibold)).foregroundStyle(ember)
                        ForEach(projects) { entry in
                            Button { selectedProject = entry.id } label: {
                                HStack {
                                    Label(entry.name, systemImage: "folder")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }.glassCard()
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Text("Standalone to-dos").font(.caption.weight(.semibold)).foregroundStyle(ember)
                Button("Add standalone task") { edit(WorkItem(title: "")) }.buttonStyle(ActionStyle())
                ForEach(store.data.items.filter { $0.project == nil && $0.objective == nil && !$0.inbox && $0.parent == nil && $0.outcome == nil }) { row($0) }
            }
        }
    }

    var inbox: some View {
        Group {
            heading("Inbox", "Capture now. Decide where it belongs later.")
            Button("Quick capture") { edit(WorkItem(title: "", inbox: true)) }
                .buttonStyle(ActionStyle(primary: true))
            ForEach(store.data.items.filter(\.inbox)) { row($0) }
        }
    }

    func row(_ work: WorkItem, startable: Bool = false, ordered: Bool = false) -> some View {
        HStack(spacing: 9) {
            if !work.inbox && work.outcome == nil {
                Button {
                    if work.completed == nil { finish(work) }
                    else { store.update { $0.reopen(work.id) } }
                } label: {
                    Image(systemName: work.completed == nil ? "square" : "checkmark.square.fill")
                        .foregroundStyle(work.completed == nil ? muted : ember)
                }.buttonStyle(.plain)
                    .accessibilityLabel(work.completed == nil ? "Complete \(work.title)" : "Reopen \(work.title)")
            }
            Button {
                edit(work)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(work.title).strikethrough(work.completed != nil)
                        .multilineTextAlignment(.leading)
                    if !work.inbox {
                        Text(detail(work)).font(.caption).foregroundStyle(muted)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain).accessibilityLabel("Edit \(work.title)")
            if startable {
                Button { start(work.id) } label: { Image(systemName: "play.fill") }
                    .buttonStyle(ActionStyle()).accessibilityLabel("Start \(work.title)")
            } else if ordered {
                Menu {
                    Button("Move earlier") { move(work, direction: -1) }
                    Button("Move later") { move(work, direction: 1) }
                } label: { Image(systemName: "arrow.up.arrow.down") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Reorder \(work.title)")
            }
        }.glassCard()
    }

    func move(_ work: WorkItem, direction: Int) {
        store.update { workspace in
            let members = workspace.items.indices.filter {
                workspace.items[$0].project == work.project && !workspace.items[$0].inbox && workspace.items[$0].parent == work.parent
            }
            guard let offset = members.firstIndex(where: { workspace.items[$0].id == work.id }),
                  members.indices.contains(offset + direction) else { return }
            workspace.items.swapAt(members[offset], members[offset + direction])
        }
    }

    func edit(_ work: WorkItem) {
        item = work
        manualSubtask = ""
        if state.route != .task { previous = state.route }
        state.route = .task
    }

    var taskEditor: some View {
        Group {
            heading(store.data.items.contains(where: { $0.id == item.id }) ? "Edit task" :
                        (item.inbox ? "Quick capture" : item.objective == nil ? "New task" : "Add lesson or task"))
            VStack(alignment: .leading, spacing: 12) {
                TextField("What do you need to do?", text: $item.title)
                    .textFieldStyle(.roundedBorder).focused($titleFocused).onSubmit(saveItem)
                    .onAppear { titleFocused = true }
                if item.objective == nil && item.parent == nil && item.seriesID == nil {
                    Toggle("Keep in Inbox", isOn: $item.inbox)
                }
                if !item.inbox {
                    if item.objective == nil {
                        Picker("Project", selection: $item.project) {
                            Text("Standalone").tag(nil as UUID?)
                            ForEach(store.data.projects) { Text($0.name).tag(Optional($0.id)) }
                        }.disabled(item.parent != nil)
                    }
                    Picker("Estimate", selection: $item.minutes) {
                        Text("Time unknown").tag(nil as Int?)
                        ForEach([5, 10, 15, 20, 25, 30, 45, 60, 90, 120, 180], id: \.self) {
                            Text("\($0) min").tag(Optional($0))
                        }
                    }
                    if item.seriesID == nil { Toggle("Deadline", isOn: Binding(get: { item.deadline != nil },
                                                      set: { item.deadline = $0 ? .now : nil }))
                    if item.deadline != nil {
                        DatePicker("Due", selection: Binding(get: { item.deadline ?? .now },
                                                               set: { item.deadline = $0 }),
                                   displayedComponents: [.date])
                    } }
                    Toggle("Pin in Up next", isOn: $item.pinned)
                    Toggle("Blocked", isOn: $item.blocked)
                    Toggle("Snooze", isOn: Binding(get: { item.snoozedUntil.map { $0 > .now } ?? false },
                                                    set: { item.snoozedUntil = $0 ? .now.addingTimeInterval(3600) : nil }))
                    if let date = item.snoozedUntil, date > .now {
                        DatePicker("Until", selection: Binding(get: { item.snoozedUntil ?? date },
                                                               set: { item.snoozedUntil = $0 }))
                    }
                }
            }.glassCard()
            if let saved = store.data.items.first(where: { $0.id == item.id }) {
                checklist(saved)
                if let rule = store.data.series.first(where: { $0.id == saved.seriesID }) {
                    seriesSummary(rule, task: saved)
                }
            }
            HStack {
                Button("Save", action: saveItem).buttonStyle(ActionStyle(primary: true))
                    .disabled(clean(item.title).isEmpty)
                Button("Cancel") { state.route = previous }.buttonStyle(ActionStyle())
                if !item.inbox && item.parent == nil && !store.data.items.contains(where: { $0.id == item.id }) {
                    Button("Make recurring") {
                        seriesDraft = TaskSeries(template: item)
                        state.route = .series
                    }.buttonStyle(ActionStyle()).disabled(clean(item.title).isEmpty)
                }
            }
        }
    }

    func saveItem() {
        item.title = clean(item.title)
        guard !item.title.isEmpty, store.save(item) else { return }
        state.route = item.inbox ? .inbox : previous
    }

    var projectEditor: some View {
        Group {
            heading(selectedProject == nil ? "New project" : "Edit project")
            VStack(alignment: .leading, spacing: 12) {
                TextField("Project name", text: $project.name).textFieldStyle(.roundedBorder)
                Picker("Status", selection: $project.status) {
                    ForEach(ProjectStatus.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }.glassCard()
            HStack {
                Button("Save project") {
                    project.name = clean(project.name)
                    guard !project.name.isEmpty else { return }
                    if store.update({ workspace in
                        if let index = workspace.projects.firstIndex(where: { $0.id == project.id }) {
                            workspace.projects[index] = project
                        } else { workspace.projects.append(project) }
                    }) {
                        selectedProject = project.id
                        state.route = .library
                    }
                }.buttonStyle(ActionStyle(primary: true)).disabled(clean(project.name).isEmpty)
                Button("Cancel") { state.route = .library }.buttonStyle(ActionStyle())
            }
        }
    }

    var settings: some View {
        Group {
            heading("Settings")
            DatePicker("Default recurring reminder", selection: defaultReminderTime,
                       displayedComponents: .hourAndMinute).glassCard()
            VStack(alignment: .leading, spacing: 12) {
                Picker("Screen edge", selection: $rightEdge) {
                    Text("Left").tag(false)
                    Text("Right").tag(true)
                }.pickerStyle(.segmented).onChange(of: rightEdge) { _, _ in reposition() }
                Slider(value: $edgeHeight, in: 0.08...0.90) { Text("Height") }
                    .onChange(of: edgeHeight) { _, _ in reposition() }
                Toggle("Show in full-screen apps", isOn: $fullScreen)
                    .onChange(of: fullScreen) { _, _ in reposition() }
                Toggle("Launch at login", isOn: $login).onChange(of: login) { _, value in
                    do {
                        if value { try SMAppService.mainApp.register() }
                        else { try SMAppService.mainApp.unregister() }
                        settingsMessage = SMAppService.mainApp.status == .requiresApproval
                            ? "Allow Wisteria in macOS Login Items." : ""
                    } catch { settingsMessage = error.localizedDescription }
                }
            }.glassCard()
            VStack(alignment: .leading, spacing: 10) {
                Text("OpenRouter").font(.headline)
                Text("For smaller steps, Wisteria sends the task title and time limit. For a lesson list, it sends the objective title and progress unit when you ask.")
                    .font(.callout).foregroundStyle(muted)
                SecureField("Personal API key", text: $key).textFieldStyle(.roundedBorder)
                HStack {
                    Button("Save key") { updateKey(clean(key)) }.buttonStyle(ActionStyle(primary: true))
                        .disabled(clean(key).isEmpty)
                    Button("Remove key") { updateKey("") }.buttonStyle(ActionStyle())
                }
                Button("Authorize saved key") { authorizeKey() }.buttonStyle(ActionStyle())
                    .disabled(authorizingKey)
                if !settingsMessage.isEmpty {
                    Text(settingsMessage).font(.caption).foregroundStyle(ember)
                }
            }.glassCard()
        }
    }

    func authorizeKey() {
        authorizingKey = true
        settingsMessage = "Waiting for macOS Keychain…"
        Task { @MainActor in
            defer { authorizingKey = false }
            do {
                _ = try await Task.detached { try RouterKey.read(allowPrompt: true) }.value
                settingsMessage = "Keychain access verified."
            } catch {
                settingsMessage = (error as? SuggestionError)?.message ?? "Keychain access couldn’t be verified."
            }
        }
    }

    func updateKey(_ token: String) {
        if RouterKey.save(token) {
            settingsMessage = token.isEmpty ? "Key removed." : "Key saved in Keychain."
            key = ""
        } else {
            settingsMessage = "Keychain couldn’t save this change."
        }
    }
}
