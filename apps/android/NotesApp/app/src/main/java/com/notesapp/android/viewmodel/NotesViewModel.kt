package com.notesapp.android.viewmodel

import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.viewModelScope
import com.notesapp.android.data.NotesApiClient
import com.notesapp.android.data.NotesApiException
import com.notesapp.android.model.CreateNoteRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class NotesViewModel(
    private val client: NotesApiClient = NotesApiClient(),
) : ViewModel() {
    private val _uiState = MutableStateFlow(NotesUiState())
    val uiState: StateFlow<NotesUiState> = _uiState.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        viewModelScope.launch {
            _uiState.update { it.copy(isLoading = true, errorMessage = null) }
            try {
                val notes = withContext(Dispatchers.IO) { client.fetchNotes() }
                _uiState.update { it.copy(notes = notes, isLoading = false) }
            } catch (error: Throwable) {
                _uiState.update {
                    it.copy(
                        isLoading = false,
                        errorMessage = error.toUserMessage(),
                    )
                }
            }
        }
    }

    fun updateDraftTitle(value: String) {
        _uiState.update { it.copy(draftTitle = value) }
    }

    fun updateDraftBody(value: String) {
        _uiState.update { it.copy(draftBody = value) }
    }

    fun dismissError() {
        _uiState.update { it.copy(errorMessage = null) }
    }

    fun createNote() {
        val state = _uiState.value
        val title = state.draftTitle.trim()
        val body = state.draftBody.trim()
        if (title.isEmpty() || body.isEmpty() || state.isSaving) {
            return
        }

        viewModelScope.launch {
            _uiState.update { it.copy(isSaving = true, errorMessage = null) }
            try {
                val created = withContext(Dispatchers.IO) {
                    client.createNote(CreateNoteRequest(title = title, body = body))
                }
                _uiState.update {
                    it.copy(
                        notes = listOf(created) + it.notes,
                        draftTitle = "",
                        draftBody = "",
                        isSaving = false,
                    )
                }
            } catch (error: Throwable) {
                _uiState.update { it.copy(isSaving = false, errorMessage = error.toUserMessage()) }
            }
        }
    }

    fun deleteNote(noteId: String) {
        viewModelScope.launch {
            try {
                withContext(Dispatchers.IO) { client.deleteNote(noteId) }
                _uiState.update { state -> state.copy(notes = state.notes.filterNot { it.id == noteId }) }
            } catch (error: Throwable) {
                _uiState.update { it.copy(errorMessage = error.toUserMessage()) }
            }
        }
    }

    private fun Throwable.toUserMessage(): String {
        return when (this) {
            is NotesApiException -> message ?: "The backend returned an error."
            else -> message ?: "Something went wrong while syncing notes."
        }
    }

    companion object {
        val Factory: ViewModelProvider.Factory = object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T {
                return NotesViewModel() as T
            }
        }
    }
}
