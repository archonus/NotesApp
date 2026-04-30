import Foundation

struct NoteEditorState: Equatable {
    var id: String?
    var title: String = ""
    var body: String = ""
    var isSaving: Bool = false
}

struct NotesUiState: Equatable {
    var notes: [Note] = []
    var editor: NoteEditorState?
    var isLoading: Bool = false
    var isSyncingNow: Bool = false
    var syncStatus: SyncStatus = .unsynced
    var errorMessage: String?
}