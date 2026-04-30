import Combine
import Foundation

@MainActor
final class NotesViewModel: ObservableObject {
    @Published var notes: [Note] = []
    @Published var draftTitle: String = ""
    @Published var draftBody: String = ""
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var syncStatus: SyncStatus = .synced
    @Published var alertMessage: String?

    private let client: NotesAPIClient
    private let store: NotesLocalStore

    init(client: NotesAPIClient = NotesAPIClient(), store: NotesLocalStore = NotesLocalStore()) {
        self.client = client
        self.store = store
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
            let cachedNotes = try await store.loadNotes()
            if cachedNotes.isEmpty {
                let remoteNotes = try await client.fetchNotes()
                try await store.replaceAll(notes: remoteNotes)
                notes = remoteNotes
            } else {
                notes = cachedNotes
            }

            Task {
                await syncNotes(notes)
            }
        } catch {
            alertMessage = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
        }
    }

    func createNote() async {
        guard canSave else { return }

        isSaving = true
        defer { isSaving = false }

        do {
            let created = try await store.createNote(title: draftTitle, body: draftBody)
            notes.insert(created, at: 0)
            draftTitle = ""
            draftBody = ""

            syncStatus = .syncing
            Task {
                await syncNote(created)
            }
        } catch {
            alertMessage = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
        }
    }

    func delete(note: Note) async {
        do {
            try await store.deleteNote(id: note.id)
            notes.removeAll { $0.id == note.id }

            syncStatus = .syncing
            Task {
                await syncDelete(note.id)
            }
        } catch {
            alertMessage = error.localizedDescription
            syncStatus = .failed(error.localizedDescription)
        }
    }

    private func syncNotes(_ notes: [Note]) async {
        syncStatus = .syncing

        var failures: [String] = []
        for note in notes {
            do {
                try await syncNote(note)
            } catch {
                failures.append(error.localizedDescription)
            }
        }

        syncStatus = failures.isEmpty ? .synced : .failed(failures.joined(separator: "; "))
    }

    private func syncNote(_ note: Note) async throws {
        do {
            _ = try await client.updateNote(id: note.id, title: note.title, body: note.body)
            syncStatus = .synced
        } catch let error as NotesAPIClient.ClientError {
            if error.statusCode == 404 {
                _ = try await client.createNote(id: note.id, title: note.title, body: note.body)
                syncStatus = .synced
            } else {
                syncStatus = .failed(error.localizedDescription)
                throw error
            }
        } catch {
            syncStatus = .failed(error.localizedDescription)
            throw error
        }
    }

    private func syncDelete(_ id: UUID) async {
        do {
            try await client.deleteNote(id: id)
            syncStatus = .synced
        } catch let error as NotesAPIClient.ClientError {
            if error.statusCode == 404 {
                syncStatus = .synced
            } else {
                syncStatus = .failed(error.localizedDescription)
            }
        } catch {
            syncStatus = .failed(error.localizedDescription)
        }
    }
}
