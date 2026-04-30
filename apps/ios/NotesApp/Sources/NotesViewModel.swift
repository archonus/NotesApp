import Combine
import Foundation

@MainActor
final class NotesViewModel: ObservableObject {
    @Published var uiState = NotesUiState()

    private let repository: NotesRepository
    private let client: NotesAPIClient
    private let store: NotesLocalStore

    init(
        client: NotesAPIClient = NotesAPIClient(),
        store: NotesLocalStore = NotesLocalStore(),
        repository: NotesRepository? = nil
    ) {
        self.client = client
        self.store = store
        self.repository = repository ?? NotesRepository(client: client, store: store)
    }

    var canSave: Bool {
        guard let editor = uiState.editor else {
            return false
        }

        let title = editor.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = editor.body.trimmingCharacters(in: .whitespacesAndNewlines)
        return !title.isEmpty && !body.isEmpty && !editor.isSaving
    }

    func refresh() async {
        updateState {
            $0.isLoading = true
            $0.errorMessage = nil
        }

        defer {
            updateState { $0.isLoading = false }
        }

        do {
            var snapshot = try await repository.loadNotes()

            if snapshot.notes.isEmpty {
                let remoteNotes = try await client.fetchNotes()
                try await store.replaceAll(notes: remoteNotes)
                snapshot = try await repository.loadNotes()
            }

            updateState {
                $0.notes = snapshot.notes
                $0.syncStatus = snapshot.syncStatus
            }

            Task { [weak self] in
                await self?.syncNow()
            }
        } catch {
            updateState {
                $0.syncStatus = .failed(error.localizedDescription)
            }
        }
    }

    func openNewNote() {
        updateState {
            $0.editor = NoteEditorState()
            $0.errorMessage = nil
        }
    }

    func openNote(_ note: Note) {
        updateState {
            $0.editor = NoteEditorState(id: note.id, title: note.title, body: note.body)
            $0.errorMessage = nil
        }
    }

    func closeEditor() {
        guard let editor = uiState.editor else {
            return
        }

        let title = editor.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = editor.body.trimmingCharacters(in: .whitespacesAndNewlines)

        Task { [weak self] in
            await self?.performSaveEditor(noteId: editor.id, title: title, body: body)
        }
    }

    func updateEditorTitle(_ value: String) {
        updateEditor { $0.title = value }
    }

    func updateEditorBody(_ value: String) {
        updateEditor { $0.body = value }
    }

    func saveEditor() {
        guard let editor = uiState.editor else {
            return
        }

        let title = editor.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = editor.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !body.isEmpty else {
            updateState { $0.errorMessage = "Title and body are required." }
            return
        }

        Task { [weak self] in
            await self?.performSaveEditor(noteId: editor.id, title: title, body: body)
        }
    }

    func deleteEditorNote() {
        guard let editor = uiState.editor else {
            return
        }

        guard let noteId = editor.id else {
            closeEditor()
            return
        }

        Task { [weak self] in
            await self?.performDeleteEditorNote(noteId: noteId)
        }
    }

    func dismissError() {
        updateState { $0.errorMessage = nil }
    }

    func syncNow() async {
        updateState {
            $0.isSyncingNow = true
            $0.errorMessage = nil
        }

        defer {
            updateState { $0.isSyncingNow = false }
        }

        let syncStatus = await repository.syncNotes(force: true)

        do {
            let snapshot = try await repository.loadNotes()
            updateState {
                $0.notes = snapshot.notes
                $0.syncStatus = syncStatus.isFailure ? syncStatus : snapshot.syncStatus
            }
        } catch {
            updateState {
                $0.syncStatus = .failed(error.localizedDescription)
            }
        }
    }

    private func performSaveEditor(noteId: String?, title: String, body: String) async {
        updateEditor { $0.isSaving = true }

        do {
            let snapshot = try await repository.saveNote(noteId: noteId, title: title, body: body)
            updateState {
                $0.notes = snapshot.notes
                $0.syncStatus = snapshot.syncStatus
                $0.editor = nil
                $0.errorMessage = nil
            }
        } catch {
            updateState {
                $0.errorMessage = error.localizedDescription
                if var editor = $0.editor {
                    editor.isSaving = false
                    $0.editor = editor
                }
            }
        }
    }

    private func performDeleteEditorNote(noteId: String) async {
        do {
            let snapshot = try await repository.deleteNote(noteId: noteId)
            updateState {
                $0.notes = snapshot.notes
                $0.syncStatus = snapshot.syncStatus
                $0.editor = nil
                $0.errorMessage = nil
            }
        } catch {
            updateState { $0.errorMessage = error.localizedDescription }
        }
    }

    private func updateEditor(_ mutate: (inout NoteEditorState) -> Void) {
        updateState { state in
            guard var editor = state.editor else {
                return
            }

            mutate(&editor)
            state.editor = editor
        }
    }

    private func updateState(_ mutate: (inout NotesUiState) -> Void) {
        var nextState = uiState
        mutate(&nextState)
        uiState = nextState
    }
}

private extension SyncStatus {
    var isFailure: Bool {
        if case .failed = self {
            return true
        }
        return false
    }
}