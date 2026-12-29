import PDFKit
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct DocumentsCard: View {
    @Environment(DashboardStore.self) private var store
    @Query(sort: \HealthDocument.date, order: .reverse) private var documents: [HealthDocument]
    @State private var scanning = false
    @State private var choosingPhoto = false
    @State private var choosingFile = false
    @State private var photo: PhotosPickerItem?
    @State private var draft: Draft?
    @State private var opened: HealthDocument?
    @State private var toRead: HealthDocument?
    @State private var reading: HealthDocument?
    @Query private var labs: [LabResult]
    @State private var busy = false
    @State private var problem: String?

    struct Draft: Identifiable { let id = UUID(); let pdf: Data; let title: String }

    var body: some View {
        Card(title: "Documents", subtitle: documents.isEmpty ? nil : "\(documents.count)", systemImage: "doc.text.fill", tint: Theme.distance) {
            if documents.isEmpty {
                EmptyState(text: "Keep blood tests, checkups, scans and prescriptions here.", systemImage: "doc.text")
            }
            VStack(spacing: 0) {
                ForEach(documents) { d in
                    Button { opened = d } label: { row(d) }.buttonStyle(.plain)
                    if d.id != documents.last?.id { Divider().padding(.leading, 52) }
                }
            }
            Menu {
                if VNDocumentCameraViewController.isSupported {
                    Button("Scan pages", systemImage: "doc.viewfinder") { scanning = true }
                }
                Button("Choose a PDF or file", systemImage: "folder") { choosingFile = true }
                Button("Choose a photo", systemImage: "photo") { choosingPhoto = true }
            } label: {
                HStack {
                    if busy { ProgressView() } else { Image(systemName: "plus") }
                    Text(busy ? "Preparing…" : "Add document")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Theme.distance)
            .disabled(busy)
            Text("Documents stay on this iPhone and in your encrypted backup. Lab values are read on the phone, and nothing is sent to AI.").font(.caption).foregroundStyle(.secondary)
        }
        .fullScreenCover(isPresented: $scanning) {
            Scanner { pages in prepare("") { try DocumentTools.pdf(pages: pages()) } } onError: { problem = $0 }
                .ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            busy = true
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    busy = false
                    problem = DocumentTools.Problem.unreadable.localizedDescription
                    return
                }
                prepare("") { try DocumentTools.pdf(from: data) }
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf, .image]) { result in
            switch result {
            case .success(let url):
                prepare(url.deletingPathExtension().lastPathComponent) {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    return try DocumentTools.pdf(from: BackupFolder.readFile(url))
                }
            case .failure(let error): problem = error.localizedDescription
            }
        }
        .sheet(item: $draft, onDismiss: { reading = toRead; toRead = nil }) { draft in
            DocumentEditor(document: nil, draft: draft) { saved in
                if [.bloodTest, .checkup].contains(saved.kind) { toRead = saved }   // straight on to its values
            }
        }
        .sheet(item: $reading) { LabReview(document: $0) }
        .sheet(item: $opened) { DocumentViewer(document: $0) }
        .alert("Documents", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") {}
        } message: { Text(problem ?? "") }
    }

    private func row(_ d: HealthDocument) -> some View {
        let count = labs.filter { $0.documentID == d.id }.count
        return HStack(spacing: 12) {
            Image(systemName: d.kind.symbol).foregroundStyle(Theme.distance)
                .frame(width: 40, height: 40).background(Theme.distance.opacity(0.15))
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("\(d.kind.name) · \(d.date.formatted(date: .abbreviated, time: .omitted))\(count > 0 ? " · \(count) values" : "")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func prepare(_ title: String, _ work: @escaping () throws -> Data) {
        busy = true
        Task {
            let result = await Task.detached { Result { try work() } }.value
            busy = false
            switch result {
            case .success(let pdf): draft = Draft(pdf: pdf, title: title)
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }
}

/// Names a new document, or edits the details of a saved one.
private struct DocumentEditor: View {
    let document: HealthDocument?
    var draft: DocumentsCard.Draft?
    var onSaved: (HealthDocument) -> Void = { _ in }
    @Environment(DashboardStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = DocumentKind.bloodTest
    @State private var date = Date.now
    @State private var notes = ""
    @State private var loaded = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            LookForm {
                Section {
                    TextField("Name, e.g. Annual blood test", text: $title)
                    Picker("Type", selection: $kind) { ForEach(DocumentKind.allCases) { Text($0.name).tag($0) } }
                    DatePicker("Date on document", selection: $date, in: ...Date.now.addingTimeInterval(60), displayedComponents: .date)
                }
                Section { TextField("Notes, e.g. doctor, what to follow up", text: $notes, axis: .vertical).lineLimit(2...8) }
                if let draft {
                    Section { PDFPreview(data: draft.pdf).frame(height: 360).listRowInsets(EdgeInsets()) } footer: {
                        Text("Takes \(draft.pdf.count.formatted(.byteCount(style: .file))) on this iPhone.")
                    }
                }
            }
            .navigationTitle(document == nil ? "New document" : "Edit details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .alert("Document", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: { Text(problem ?? "") }
        }
        .interactiveDismissDisabled(document == nil)   // a scan shouldn't vanish with one swipe
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let document { title = document.title; kind = document.kind; date = document.date; notes = document.notes }
            else { title = draft?.title ?? "" }
        }
    }

    private func save() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = document ?? HealthDocument(title: "", kind: kind)
        var newFile: UUID?
        if document == nil, let draft {
            let id = UUID()
            do { try store.documentFiles.save(draft.pdf, id: id) } catch {
                problem = "The file couldn't be saved. \(error.localizedDescription)"
                return
            }
            target.fileID = id
            newFile = id
        }
        target.title = name.isEmpty ? kind.name : name
        target.kindRaw = kind.rawValue
        target.date = date
        target.notes = notes
        target.updatedAt = .now
        if document == nil { context.insert(target) }
        let id = target.id
        for r in (try? context.fetch(FetchDescriptor<LabResult>(predicate: #Predicate { $0.documentID == id }))) ?? [] where r.date != date {
            r.date = date   // values follow the date of their report
            r.updatedAt = .now
        }
        do { try context.save(); onSaved(target); dismiss() } catch {
            context.rollback()
            if let newFile { store.documentFiles.delete(newFile) }
            problem = error.localizedDescription
        }
    }
}

private struct DocumentViewer: View {
    let document: HealthDocument
    @Environment(DashboardStore.self) private var store
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var data: Data?
    @State private var loaded = false
    @State private var shareURL: URL?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var readingValues = false
    @Query private var labs: [LabResult]
    private var values: [LabResult] { labs.filter { $0.documentID == document.id } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(document.kind.name) · \(document.date.formatted(date: .long, time: .omitted))").font(.subheadline).foregroundStyle(.secondary)
                    if !document.notes.isEmpty { Text(document.notes).font(.subheadline) }
                    Button { readingValues = true } label: {
                        Label(values.isEmpty ? "Read lab values" : "Edit \(values.count) lab values", systemImage: "testtube.2").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(Theme.hrv).padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                if let data { PDFPreview(data: data).ignoresSafeArea(edges: .bottom) }
                else if loaded {
                    ContentUnavailableView("No file here", systemImage: "doc.questionmark",
                                           description: Text(store.useDemoData ? "Demo documents don't have a file." : "Restore your backup from its folder to bring the file back."))
                } else { ProgressView().frame(maxHeight: .infinity) }
            }
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if let shareURL { ShareLink("Share", item: shareURL) }
                        Button("Edit details", systemImage: "pencil") { editing = true }
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("More")
                }
            }
            .confirmationDialog("Delete this document?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: remove)
            } message: { Text("It's removed from this iPhone\(values.isEmpty ? "" : ", with its \(values.count) lab values"). If backup is on, an encrypted copy of the file stays in your backup folder.") }
        }
        .sheet(isPresented: $readingValues) { LabReview(document: document) }
        .sheet(isPresented: $editing) { DocumentEditor(document: document) }
        .task {
            let files = store.documentFiles
            if let id = document.fileID { data = await Task.detached { files.load(id) }.value }
            loaded = true
            if let data { shareURL = Self.copyToShare(data, title: document.title) }
        }
        .onDisappear { if let shareURL { try? FileManager.default.removeItem(at: shareURL.deletingLastPathComponent()) } }
    }

    /// A readable file name for sharing, in a folder that's removed when you close the document.
    private static func copyToShare(_ data: Data, title: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-").prefix(80)
        let url = folder.appending(path: "\(name).pdf")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return url
        } catch { return nil }
    }

    private func remove() {
        let file = document.fileID
        values.forEach(context.delete)
        context.delete(document)
        do { try context.save() } catch { context.rollback(); return }
        if let file { store.documentFiles.delete(file) }
        dismiss()
    }
}

struct PDFPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.backgroundColor = .secondarySystemBackground
        v.document = PDFDocument(data: data)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}

/// Apple's document scanner: finds the edges and straightens each page.
private struct Scanner: UIViewControllerRepresentable {
    /// The pages are read one at a time, off the main thread.
    let onScan: (@escaping () -> [Data]) -> Void
    let onError: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(onScan: @escaping (@escaping () -> [Data]) -> Void, onError: @escaping (String) -> Void) {
        self.onScan = onScan
        self.onError = onError
    }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let c = VNDocumentCameraViewController()
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: Scanner
        init(_ parent: Scanner) { self.parent = parent }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 {
                parent.onScan { (0..<scan.pageCount).compactMap { i in autoreleasepool { scan.imageOfPage(at: i).jpegData(compressionQuality: 0.9) } } }
            }
            parent.dismiss()
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { parent.dismiss() }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onError(error.localizedDescription)
            parent.dismiss()
        }
    }
}
