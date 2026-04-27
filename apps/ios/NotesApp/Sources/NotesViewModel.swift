import Combine
import Foundation

@MainActor
final class NotesViewModel: ObservableObject {
    @Published var notes: [Note] = []
    @Published var draftTitle: String = ""
    @Published var draftBody: String = ""
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var alertMessage: String?

    private let client: NotesAPIClient

    init(client: NotesAPIClient = NotesAPIClient()) {
        self.client = client
    }

    var canSave: Bool {
        let title = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = draftBody.trimmingCharacters(in: .whitespacesAndNewlines)
        return !title.isEmpty && !body.isEmpty && !isSaving
    }

    func refresh() async {
        isLoading = true
        defer { isLoading = false }

        do {
            notes = try await client.fetchNotes()
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func createNote() async {
        guard canSave else { return }

        isSaving = true
        defer { isSaving = false }

        do {
            let created = try await client.createNote(title: draftTitle, body: draftBody)
            notes.insert(created, at: 0)
            draftTitle = ""
            draftBody = ""
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    func delete(note: Note) async {
        do {
            try await client.deleteNote(id: note.id)
            notes.removeAll { $0.id == note.id }
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
