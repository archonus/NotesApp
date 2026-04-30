package com.notesapp.android.viewmodel

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.notesapp.android.data.NotesRepository
import com.notesapp.android.model.Note
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

import kotlinx.coroutines.flow.collectLatest
class NotesViewModel(
    private val repository: NotesRepository,
) : ViewModel() {
    private val _uiState = MutableStateFlow(NotesUiState(isLoading = true))
    val uiState: StateFlow<NotesUiState> = _uiState.asStateFlow()

    init {
        loadNotes()
        if (repository.syncStatus.value != SyncStatus.Synced) {
            syncNow()
        }
        viewModelScope.launch {
            repository.syncStatus.collectLatest { syncStatus ->
                _uiState.update { state ->
                    state.copy(syncStatus = syncStatus)
                }
            }
        }
    }

    fun openNewNote() {
        _uiState.update { it.copy(editor = NoteEditorState()) }
    }

    fun openNote(note: Note) {
        _uiState.update {
            it.copy(
                editor = NoteEditorState(
                    id = note.id,
                    title = note.title,
                    body = note.body,
                ),
            )
        }
    }

    fun closeEditor() {
        _uiState.value.editor?.let { editor ->
            val title = editor.title.trim()
            val body = editor.body.trim()
            viewModelScope.launch {
                _uiState.update { state ->
                    state.copy(
                        editor = state.editor?.copy(isSaving = true),
                        errorMessage = null,
                    )
                }

                runCatching {
                    withContext(Dispatchers.IO) {
                        repository.saveNote(editor.id, title, body)
                    }
                }.onSuccess { notes ->
                    _uiState.update {
                        it.copy(
                            notes = notes,
                            editor = null,
                        )
                    }
                }.onFailure { error ->
                    _uiState.update {
                        it.copy(
                            editor = it.editor?.copy(isSaving = false),
                            errorMessage = error.toUserMessage(),
                        )
                    }
                }
            }
        }
        _uiState.update { it.copy(editor = null, errorMessage = null) }
    }

    fun updateEditorTitle(value: String) {
        _uiState.update { state -> state.copy(editor = state.editor?.copy(title = value)) }
    }

    fun updateEditorBody(value: String) {
        _uiState.update { state -> state.copy(editor = state.editor?.copy(body = value)) }
    }

    fun saveEditor() {
        val editor = _uiState.value.editor ?: return
        val title = editor.title.trim()
        val body = editor.body.trim()
        if (title.isBlank() || body.isBlank()) {
            _uiState.update { it.copy(errorMessage = "Title and body are required.") }
            return
        }

        viewModelScope.launch {
            _uiState.update { state ->
                state.copy(
                    editor = state.editor?.copy(isSaving = true),
                    errorMessage = null,
                )
            }

            runCatching {
                withContext(Dispatchers.IO) {
                    repository.saveNote(editor.id, title, body)
                }
            }.onSuccess { notes ->
                _uiState.update {
                    it.copy(
                        notes = notes,
                        editor = null,
                    )
                }
            }.onFailure { error ->
                _uiState.update {
                    it.copy(
                        editor = it.editor?.copy(isSaving = false),
                        errorMessage = error.toUserMessage(),
                    )
                }
            }
        }
    }

    fun deleteEditorNote() {
        val editor = _uiState.value.editor ?: return
        val noteId = editor.id
        if (noteId == null) {
            closeEditor()
            return
        }

        viewModelScope.launch {
            runCatching {
                withContext(Dispatchers.IO) {
                    repository.deleteNote(noteId)
                }
            }.onSuccess { notes ->
                _uiState.update {
                    it.copy(
                        notes = notes,
                        editor = null,
                    )
                }
            }.onFailure { error ->
                _uiState.update { it.copy(errorMessage = error.toUserMessage()) }
            }
        }
    }

    fun dismissError() {
        _uiState.update { it.copy(errorMessage = null) }
    }

    fun syncNow() {
        viewModelScope.launch {
            _uiState.update { it.copy(isSyncingNow = true, errorMessage = null) }

            runCatching {
                withContext(Dispatchers.IO) {
                    repository.syncNotes(force = true)
                    repository.loadNotes()
                }
            }.onSuccess { syncedNotes ->
                _uiState.update {
                    it.copy(
                        notes = syncedNotes,
                        isSyncingNow = false,
                    )
                }
            }.onFailure { error ->
                _uiState.update {
                    it.copy(
                        isSyncingNow = false,

                    )
                }
            }
        }
    }

    private fun loadNotes() {
        viewModelScope.launch {
            val notes = withContext(Dispatchers.IO) {
                repository.loadNotes()
            }
            _uiState.update { it.copy(notes = notes, isLoading = false) }
        }
    }

    private fun Throwable.toUserMessage(): String {
        return message ?: "Something went wrong while saving notes."
    }

    companion object {
        fun Factory(context: Context): ViewModelProvider.Factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T {
                return NotesViewModel(NotesRepository(context.applicationContext)) as T
            }
        }
    }
}
