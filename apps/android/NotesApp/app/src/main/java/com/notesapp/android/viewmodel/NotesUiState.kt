package com.notesapp.android.viewmodel

import com.notesapp.android.model.Note

data class NoteEditorState(
    val id: String? = null,
    val title: String = "",
    val body: String = "",
    val isSaving: Boolean = false,
)

data class NotesUiState(
    val notes: List<Note> = emptyList(),
    val isLoading: Boolean = false,
    val isSyncingNow: Boolean = false,
    val editor: NoteEditorState? = null,
    val errorMessage: String? = null,
    val syncStatus: SyncStatus = SyncStatus.Unsynced,
)
