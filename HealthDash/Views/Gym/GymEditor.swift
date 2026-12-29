import SwiftData
import SwiftUI

/// Logs a session. Every change is saved straight away, so closing the app loses nothing.
struct GymEditor: View {
    @Bindable var session: GymSession
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(RestTimer.self) private var rest
    @Query(sort: \GymSession.start, order: .reverse) private var history: [GymSession]
    @State private var showPicker = false
    @State private var confirmDelete = false
    @State private var confirmFinish = false
    @State private var newRecord: String?
    @State private var recordCount = 0

    /// Training right now, so sets get ticked off and rest is timed.
    private var isLive: Bool { !session.isFinished }
    private var pastSessions: [GymSession] {
        history.filter { $0.isFinished && $0.id != session.id && !($0.exercises ?? []).isEmpty }
    }
    private var openSets: Int { session.orderedExercises.flatMap(\.orderedSets).filter { !$0.isDone && $0.reps > 0 }.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if session.orderedExercises.isEmpty { startOptions }
                    ForEach(session.orderedExercises) { exercise in
                        ExerciseEditor(exercise: exercise, isLive: isLive,
                                       previous: GymLibrary.lastSets(of: exercise.name, before: session, history: history),
                                       onDone: setDone)
                    }
                    Button { showPicker = true } label: {
                        Label("Add exercise", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 16))

                    Card(title: "Notes", systemImage: "note.text", tint: .secondary) {
                        TextField("How did it go?", text: $session.notes, axis: .vertical).lineLimit(2...6)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(PageBackground(tint: Theme.strength))
            .tint(Theme.strength)
            .navigationTitle(isLive ? "Training" : "Gym log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom) { RestBar().animation(.snappy, value: rest.endsAt) }
            .overlay(alignment: .top) { recordBanner }
        }
        .sheet(isPresented: $showPicker) {
            ExercisePicker(history: pastSessions) { name, muscle in
                GymLibrary.add(name, muscle: muscle, to: session, history: history, in: context)
            }
        }
        .sensoryFeedback(.success, trigger: recordCount)
        .sensoryFeedback(.warning, trigger: rest.finishedCount)
        .onChange(of: session.title) { session.touch() }
        .onChange(of: session.notes) { session.touch() }
        .interactiveDismissDisabled(!isLive)   // a finished log is tidied up by Done
        .confirmationDialog("Delete this gym log?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                rest.stop()
                context.delete(session)
                try? context.save()
                dismiss()
            }
        } message: { Text("The workout in Apple Health isn't affected.") }
        .confirmationDialog("Finish without the unticked sets?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("Finish") { finish() }
            Button("Tick them all and finish") {
                session.orderedExercises.flatMap(\.orderedSets).filter { $0.reps > 0 }.forEach { $0.isDone = true }
                finish()
            }
        } message: { Text("\(openSets) set\(openSets == 1 ? " isn't" : "s aren't") ticked.") }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if isLive { Button("Close") { try? context.save(); dismiss() } }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker("Rest timer", selection: Bindable(rest).length) {
                    Text("Off").tag(0)
                    ForEach([60, 90, 120, 180, 240], id: \.self) { Text("\($0) s").tag($0) }
                }
                .pickerStyle(.menu)
                if session.workoutID != nil {
                    Button("Unlink from workout", systemImage: "link") { session.unlink() }
                }
                Button("Delete log", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(isLive ? "Finish" : "Done") {
                if isLive && openSets > 0 { confirmFinish = true } else { finish() }
            }
            .fontWeight(.semibold)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Name, e.g. Push day", text: $session.title)
                .font(.title2.weight(.bold))
            HStack(spacing: 6) {
                Text(session.start.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute()))
                if isLive { Text("·"); Text(session.start, style: .timer).monospacedDigit() }
                if session.workoutID != nil { Label("Linked", systemImage: "applewatch").foregroundStyle(Theme.workouts) }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    @ViewBuilder private var startOptions: some View {
        if pastSessions.isEmpty {
            Card(title: "First session", systemImage: "dumbbell.fill", tint: Theme.strength) {
                Text("Add your first exercise. Next time you can repeat this session in one tap.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            Card(title: "Repeat a session", systemImage: "arrow.counterclockwise", tint: Theme.strength) {
                VStack(spacing: 0) {
                    ForEach(recentTemplates) { old in
                        Button { GymLibrary.repeatSession(old, into: session, in: context) } label: {
                            GymSessionRow(session: old)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// The latest session of each name, so Push, Pull and Legs are all one tap away.
    private var recentTemplates: [GymSession] {
        var seen = Set<String>()
        return Array(pastSessions.filter { seen.insert($0.displayTitle.lowercased()).inserted }.prefix(4))
    }

    @ViewBuilder private var recordBanner: some View {
        if let newRecord {
            Label(newRecord, systemImage: "trophy.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(Theme.record, in: Capsule())
                .shadow(color: Theme.record.opacity(0.5), radius: 14, y: 4)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func setDone(_ set: GymSet, _ exercise: GymExercise) {
        session.touch()
        try? context.save()
        guard set.isDone else { return }
        rest.start()
        guard !set.isWarmup, let now = GymMath.oneRepMax(set.value) else { return }
        let earlier = pastSessions.filter { $0.start < session.start }.flatMap(\.logged).filter { $0.name == exercise.name }.flatMap(\.sets)
        let today = session.orderedExercises.filter { $0.name == exercise.name }.flatMap(\.orderedSets)
            .filter { $0.isDone && $0.id != set.id }.map(\.value)
        guard let past = GymMath.bestOneRepMax(earlier), now > max(past, GymMath.bestOneRepMax(today) ?? 0) + 0.001 else { return }
        recordCount += 1
        withAnimation(.bouncy) { newRecord = "New best: \(exercise.name) \(GymMath.setText(set.value))" }
        let count = recordCount
        Task {
            try? await Task.sleep(for: .seconds(3))
            if count == recordCount { withAnimation { newRecord = nil } }
        }
    }

    private func finish() {
        rest.stop()
        GymLibrary.finish(session, in: context)
        dismiss()
    }
}

private struct ExerciseEditor: View {
    @Bindable var exercise: GymExercise
    let isLive: Bool
    let previous: [SetValue]
    let onDone: (GymSet, GymExercise) -> Void
    @Environment(\.modelContext) private var context

    var body: some View {
        Card(title: exercise.name, subtitle: exercise.muscle.name, systemImage: "dumbbell.fill", tint: Theme.strength) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Text("Set").frame(width: 34)
                    Text("Last time").frame(maxWidth: .infinity, alignment: .leading)
                    Text("kg").frame(width: 72)
                    Text("Reps").frame(width: 56)
                    if isLive { Color.clear.frame(width: 36, height: 1) }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

                ForEach(Array(exercise.orderedSets.enumerated()), id: \.element.id) { index, set in
                    SetRow(set: set, number: index + 1, isLive: isLive,
                           previous: index < previous.count ? previous[index] : nil,
                           onDone: { onDone(set, exercise) },
                           onDelete: { context.delete(set); exercise.session?.touch() })
                }

                HStack {
                    Button("Add set", systemImage: "plus") { GymLibrary.addSet(to: exercise, in: context) }
                    Spacer()
                    Button("Remove exercise", systemImage: "trash", role: .destructive) {
                        exercise.session?.touch()
                        context.delete(exercise)
                    }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
                .padding(.top, 4)
            }
        }
    }
}

private struct SetRow: View {
    @Bindable var set: GymSet
    let number: Int
    let isLive: Bool
    let previous: SetValue?
    let onDone: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Toggle("Warm-up set", isOn: $set.isWarmup)
                Button("Delete set", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Text(set.isWarmup ? "W" : "\(number)")
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(set.isWarmup ? Color.orange : Color.primary)
                    .frame(width: 34, height: 36)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
            }
            .accessibilityLabel(set.isWarmup ? "Warm-up set options" : "Set \(number) options")

            Text(previous.map(GymMath.setText) ?? "–")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)

            NumberField(label: "Weight in kilograms", value: $set.weight, allowsDecimal: true).frame(width: 72)
            NumberField(label: "Reps", value: Binding(get: { Double(set.reps) }, set: { set.reps = Int(min($0, 999)) }), allowsDecimal: false)
                .frame(width: 56)

            if isLive {
                Button {
                    set.isDone.toggle()
                    onDone()
                } label: {
                    Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(set.isDone ? Theme.workouts : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 40)
                }
                .buttonStyle(.plain)
                .disabled(set.reps <= 0)
                .accessibilityLabel(set.isDone ? "Set done" : "Mark set done")
            }
        }
        .onChange(of: set.weight) { set.exercise?.session?.touch() }
        .onChange(of: set.reps) { set.exercise?.session?.touch() }
        .onChange(of: set.isWarmup) { set.exercise?.session?.touch() }
    }
}

/// Saves on every key press, so nothing is lost if you tap away mid-edit.
struct NumberField: View {
    let label: String
    @Binding var value: Double
    let allowsDecimal: Bool
    /// Must cover every digit that matters, because what is shown is what is kept.
    var digits = 2
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(allowsDecimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .font(.wide(.body, .semibold).monospacedDigit())
            .frame(height: 36)
            .background(.quaternary.opacity(focused ? 1 : 0.6), in: RoundedRectangle(cornerRadius: 10))
            .focused($focused)
            .accessibilityLabel(label)
            .onAppear { text = shown(value) }
            .onChange(of: text) { _, new in
                if let v = GymMath.parseNumber(new) {
                    if v != value { value = v }
                } else {
                    text = shown(value)
                }
            }
            .onChange(of: value) { _, new in
                if GymMath.parseNumber(text) != new { text = shown(new) }
            }
            .toolbar {
                if focused {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { focused = false }
                    }
                }
            }
    }

    private func shown(_ v: Double) -> String { Self.text(v, digits: digits) }

    static func text(_ v: Double, digits: Int) -> String {
        v == 0 ? "" : v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never))
    }
}

struct ExercisePicker: View {
    let history: [GymSession]
    let onPick: (String, Muscle) -> Void
    @Environment(\.isTrippy) private var trippy
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var custom = false
    @State private var customMuscle = Muscle.chest

    private struct Item: Identifiable { let name: String; let muscle: Muscle; var id: String { name } }

    private var used: [Item] {
        var seen = Set<String>()
        return history.flatMap(\.orderedExercises)
            .filter { seen.insert($0.name).inserted }
            .map { Item(name: $0.name, muscle: $0.muscle) }
    }

    private func matches(_ item: Item) -> Bool {
        search.isEmpty || item.name.localizedCaseInsensitiveContains(search) || item.muscle.name.localizedCaseInsensitiveContains(search)
    }

    private var typed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let recent = used
        let names = Set(recent.map(\.name))
        let catalog = ExerciseCatalog.all.map { Item(name: $0.name, muscle: $0.primary) }
        let isKnown = (recent + catalog).contains { $0.name.caseInsensitiveCompare(typed) == .orderedSame }
        NavigationStack {
            List {
                if !typed.isEmpty && !isKnown {
                    Button("Create “\(typed)”", systemImage: "plus.circle.fill") { custom = true }
                }
                let mine = recent.filter(matches)
                if !mine.isEmpty {
                    Section("Yours") { ForEach(search.isEmpty ? Array(mine.prefix(8)) : mine) { row($0) } }
                }
                ForEach(Muscle.allCases) { muscle in
                    let items = catalog.filter { $0.muscle == muscle && matches($0) && (search.isEmpty || !names.contains($0.name)) }
                    if !items.isEmpty { Section(muscle.name) { ForEach(items) { row($0) } } }
                }
            }
            .themedForm()
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Exercise or muscle")
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .sheet(isPresented: $custom) {
                NavigationStack {
                    LookForm {
                        Picker("Main muscle", selection: $customMuscle) {
                            ForEach(Muscle.allCases) { Text($0.name).tag($0) }
                        }
                    }
                    .navigationTitle(typed)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Add") { custom = false; pick(typed, customMuscle) }
                        }
                    }
                }
                .presentationDetents([.height(220)])
            }
        }
    }

    private func row(_ item: Item) -> some View {
        Button { pick(item.name, item.muscle) } label: {
            LabeledContent(item.name, value: item.muscle.name)
        }
        .tint(.primary)
        .listRowBackground(trippy ? PixelArt.glass : nil)
    }

    private func pick(_ name: String, _ muscle: Muscle) {
        onPick(name, muscle)
        dismiss()
    }
}
