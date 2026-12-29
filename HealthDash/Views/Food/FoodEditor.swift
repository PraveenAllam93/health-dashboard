import PhotosUI
import SwiftData
import SwiftUI

/// Adds or edits one meal. Nothing is stored until Save.
struct FoodEditor: View {
    var entry: FoodEntry?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Date.now
    @State private var meal = Meal.at(.now)
    @State private var kcal = 0.0
    @State private var protein = 0.0
    @State private var carbs = 0.0
    @State private var fat = 0.0
    @State private var notes = ""
    @State private var photo: Data?
    @State private var photoChanged = false
    @State private var estimate: FoodEstimate?
    @State private var estimatedBy: String?
    @State private var range: ClosedRange<Double>?
    @State private var picked: PhotosPickerItem?
    @State private var showCamera = false
    @State private var sending: Outgoing?
    @State private var busy = false
    @State private var problem: String?
    @State private var confirmDelete = false

    struct Outgoing: Identifiable { let id = UUID(); let photo: Data; let hint: String }

    private var canSave: Bool { !busy && (!name.trimmingCharacters(in: .whitespaces).isEmpty || photo != nil || kcal > 0) }

    var body: some View {
        NavigationStack {
            LookForm {
                photoSection
                Section {
                    TextField("What did you eat? e.g. 2 rotis, dal, curd", text: $name, axis: .vertical)
                    Picker("Meal", selection: $meal) { ForEach(Meal.allCases) { Text($0.name).tag($0) } }
                    DatePicker("Time", selection: $date, in: ...Date.now.addingTimeInterval(60))
                }
                Section {
                    amount("Calories", $kcal, "kcal")
                    amount("Protein", $protein, "g")
                    amount("Carbs", $carbs, "g")
                    amount("Fat", $fat, "g")
                } footer: {
                    if let range {
                        Text("AI estimate, likely between \(Fmt.number(range.lowerBound)) and \(Fmt.number(range.upperBound)) kcal. Photos can't show oil or hidden ingredients, so correct anything that looks wrong.")
                    }
                }
                if let estimate {
                    Section("What the AI saw") {
                        ForEach(estimate.items, id: \.self) { item in
                            LabeledContent(item.name, value: "\(Fmt.number(item.grams)) g · \(Fmt.number(item.kcal)) kcal")
                        }
                        if !estimate.note.isEmpty { Text(estimate.note).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                Section { TextField("Notes", text: $notes, axis: .vertical) }
                if entry != nil {
                    Button("Delete meal", role: .destructive) { confirmDelete = true }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(entry == nil ? "Add food" : "Edit food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
        }
        .onAppear(perform: load)
        .onChange(of: date) { if entry == nil { meal = Meal.at(date) } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { await use(data) }
                else { problem = PhotoTools.Problem.unreadable.localizedDescription }
                picked = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            Camera { data in Task { await use(data) } }.ignoresSafeArea()
        }
        .sheet(item: $sending) { SendApproval(outgoing: $0, onSend: send) }
        .alert("Food", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
        .confirmationDialog("Delete this meal and its photo?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: remove)
        }
    }

    @ViewBuilder private var photoSection: some View {
        Section {
            if let photo, let image = UIImage(data: photo) {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(maxWidth: .infinity).frame(height: 220).clipped()
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Meal photo")
                Button(action: review) {
                    HStack {
                        Label(busy ? "Estimating…" : "Estimate calories with AI", systemImage: "sparkles")
                        if busy { Spacer(); ProgressView() }
                    }
                    .fontWeight(.semibold)
                }
                .disabled(busy)
            }
            HStack {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Camera", systemImage: "camera.fill").frame(maxWidth: .infinity) }
                }
                PhotosPicker(selection: $picked, matching: .images) {
                    Label("Photos", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .disabled(busy)
        } footer: {
            if let photo { Text("Saved at \(photo.count.formatted(.byteCount(style: .file))) on this iPhone.") }
        }
    }

    private func amount(_ title: String, _ value: Binding<Double>, _ unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            NumberField(label: title, value: value, allowsDecimal: true).frame(width: 84)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }

    // MARK: Actions

    private func load() {
        guard let entry, name.isEmpty, photo == nil else { return }
        name = entry.name; date = entry.date; meal = entry.meal; kcal = entry.kcal; notes = entry.notes
        protein = entry.protein ?? 0; carbs = entry.carbs ?? 0; fat = entry.fat ?? 0
        photo = entry.photoID.flatMap(PhotoStore.shared.load)
        estimatedBy = entry.estimatedBy
        if let low = entry.kcalLow, let high = entry.kcalHigh, low <= high { range = low...high }
    }

    private func use(_ data: Data) async {
        busy = true
        defer { busy = false }
        do {
            photo = try await Task.detached { try PhotoTools.shrink(data) }.value
            photoChanged = true
            estimate = nil
        } catch { problem = error.localizedDescription }
    }

    private func review() {
        guard OpenRouter.hasKey else { problem = OpenRouter.Problem.noKey.localizedDescription; return }
        guard let photo else { return }
        Task {
            busy = true
            defer { busy = false }
            do { sending = Outgoing(photo: try await Task.detached { try PhotoTools.withoutFaces(photo) }.value, hint: name) }
            catch { problem = error.localizedDescription }
        }
    }

    private func send(_ outgoing: Outgoing) {
        Task {
            busy = true
            defer { busy = false }
            let model = OpenRouter.model
            do {
                let e = try await OpenRouter.estimate(photo: outgoing.photo, hint: outgoing.hint, model: model)
                estimate = e
                estimatedBy = model
                range = e.kcal_low...e.kcal_high
                if name.trimmingCharacters(in: .whitespaces).isEmpty { name = e.name }
                kcal = e.kcal.rounded(); protein = e.protein_g.rounded(); carbs = e.carbs_g.rounded(); fat = e.fat_g.rounded()
            } catch { problem = error.localizedDescription }
        }
    }

    private func save() {
        let target = entry ?? FoodEntry()
        if photoChanged, let photo {
            let id = UUID()
            do { try PhotoStore.shared.save(photo, id: id) } catch {
                problem = "The photo couldn't be saved. \(error.localizedDescription)"
                return
            }
            if let old = target.photoID { PhotoStore.shared.delete(old) }
            target.photoID = id
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.name = trimmed.isEmpty ? meal.name : trimmed
        target.date = date
        target.mealRaw = meal.rawValue
        target.kcal = kcal
        target.protein = protein > 0 ? protein : nil
        target.carbs = carbs > 0 ? carbs : nil
        target.fat = fat > 0 ? fat : nil
        target.notes = notes
        target.estimatedBy = estimatedBy
        target.kcalLow = range?.lowerBound
        target.kcalHigh = range?.upperBound
        target.updatedAt = .now
        if entry == nil { context.insert(target) }
        do { try context.save(); dismiss() } catch { problem = error.localizedDescription }
    }

    private func remove() {
        guard let entry else { return }
        if let id = entry.photoID { PhotoStore.shared.delete(id) }
        context.delete(entry)
        try? context.save()
        dismiss()
    }
}

/// Shows exactly what will leave the phone. Nothing is sent without tapping Send.
private struct SendApproval: View {
    let outgoing: FoodEditor.Outgoing
    let onSend: (FoodEditor.Outgoing) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let image = UIImage(data: outgoing.photo) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .frame(maxHeight: 340).frame(maxWidth: .infinity)
                            .accessibilityLabel("The photo that will be sent")
                    }
                    LabeledContent("Description", value: outgoing.hint.isEmpty ? "None" : outgoing.hint)
                    LabeledContent("Model", value: OpenRouter.models.first { $0.id == OpenRouter.model }?.name ?? OpenRouter.model)
                    LabeledContent("Size", value: outgoing.photo.count.formatted(.byteCount(style: .file)))
                    Text("This photo and description go to OpenRouter and one AI provider that promises not to keep them. Check that nothing personal is visible.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button { dismiss(); onSend(outgoing) } label: {
                        Text("Send").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .padding()
            }
            .navigationTitle("Send this to AI?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct Camera: UIViewControllerRepresentable {
    let onPhoto: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: Camera
        init(_ parent: Camera) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.9) { parent.onPhoto(data) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
