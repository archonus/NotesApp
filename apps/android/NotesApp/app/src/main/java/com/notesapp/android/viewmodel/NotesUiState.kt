package com.notesapp.android.viewmodel

import com.notesapp.android.model.Note

data class NotesUiState(
    val notes: List<Note> = emptyList(),
    val draftTitle: String = "",
    val draftBody: String = "",
    val isLoading: Boolean = false,
    val isSaving: Boolean = false,
    val errorMessage: String? = null,
)
