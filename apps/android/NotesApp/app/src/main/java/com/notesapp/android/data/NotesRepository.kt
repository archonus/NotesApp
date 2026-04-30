package com.notesapp.android.data

import android.content.Context
import com.notesapp.android.model.CreateNoteRequest
import com.notesapp.android.model.Note
import com.notesapp.android.model.UpdateNoteRequest
import com.notesapp.android.model.newNoteId
import com.notesapp.android.viewmodel.SyncStatus
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

class NotesRepository(
    context: Context,
    private val client: NotesApiClient = NotesApiClient(),
) {
    private val localStore = NotesLocalStore(context)

    private val _syncStatus = MutableStateFlow<SyncStatus>(SyncStatus.Synced)
    val syncStatus: StateFlow<SyncStatus> = _syncStatus.asStateFlow()

    suspend fun loadNotes(): List<Note> {
        return localStore.readNotes().sortedByDescending { it.updatedAt }
    }

    suspend fun saveNote(noteId: String?, title: String, body: String): List<Note> = withContext(Dispatchers.IO) {
        val notes = localStore.readNotes().toMutableList()
        val timestamp = System.currentTimeMillis()
        val existing = noteId?.let { id -> notes.firstOrNull { it.id == id } }
        val note = Note(
            id = existing?.id ?: noteId ?: newNoteId(),
            title = title.trim(),
            body = body.trim(),
            createdAt = existing?.createdAt ?: timestamp,
            updatedAt = timestamp,
        )

        upsert(notes, note)
        localStore.writeNotes(notes.sortedByDescending { it.updatedAt })

        _syncStatus.value = SyncStatus.Syncing
        when (val syncResult = syncNote(note)) {
            is SyncResult.Success -> {
                if (syncResult.note != null) {
                    val syncedNotes = localStore.readNotes().toMutableList()
                    upsert(syncedNotes, syncResult.note)
                    localStore.writeNotes(syncedNotes.sortedByDescending { it.updatedAt })
                }
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        localStore.readNotes().sortedByDescending { it.updatedAt }
    }

    suspend fun deleteNote(noteId: String): List<Note> = withContext(Dispatchers.IO) {
        val notes = localStore.readNotes().filterNot { it.id == noteId }.toMutableList()
        localStore.writeNotes(notes.sortedByDescending { it.updatedAt })

        _syncStatus.value = SyncStatus.Syncing

        when (val syncResult = syncDelete(noteId)) {
            is SyncResult.Success -> {
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        notes.sortedByDescending { it.updatedAt }
    }

    suspend fun syncNotes(notes: List<Note>) = withContext(Dispatchers.IO) {
        _syncStatus.value = SyncStatus.Syncing
        val refreshed = notes.toMutableList()
        val errors = mutableListOf<String>()
        var changed = false

        for (note in notes) {
            when (val syncResult = syncNote(note)) {
                is SyncResult.Success -> {
                    if (syncResult.note != null) {
                        upsert(refreshed, syncResult.note)
                        changed = true
                    }
                }

                is SyncResult.Failure -> {
                    errors.add("${note.title.ifBlank { note.id }}: ${syncResult.errorMessage}")
                }
            }
        }

        if (changed) {
            localStore.writeNotes(refreshed.sortedByDescending { it.updatedAt })
        }

        _syncStatus.value = if (errors.isEmpty()) {
            SyncStatus.Synced
        } else {
            SyncStatus.Failed(errors.joinToString("; "))
        }
    }

    private suspend fun syncNote(note: Note): SyncResult {
        return runCatching {
            client.updateNote(
                note.id,
                UpdateNoteRequest(
                    title = note.title,
                    body = note.body,
                ),
            )
        }.fold(
            onSuccess = { synced -> SyncResult.Success(synced) },
            onFailure = { error ->
                if (error is NotesApiException && error.statusCode == 404) {
                    runCatching {
                        client.createNote(
                            CreateNoteRequest(
                                id = note.id,
                                title = note.title,
                                body = note.body,
                            ),
                        )
                    }.fold(
                        onSuccess = { created -> SyncResult.Success(created) },
                        onFailure = { createError ->
                            SyncResult.Failure(createError.message ?: "Failed to create note during sync")
                        },
                    )
                } else {
                    SyncResult.Failure(error.message ?: "Failed to sync note")
                }
            },
        )
    }

    private suspend fun syncDelete(noteId: String): SyncResult {
        return runCatching {
            client.deleteNote(noteId)
        }.fold(
            onSuccess = { SyncResult.Success() },
            onFailure = { error -> SyncResult.Failure(error.message ?: "Failed to delete note during sync") },
        )
    }

    private sealed class SyncResult {
        data class Success(val note: Note? = null) : SyncResult()
        data class Failure(val errorMessage: String) : SyncResult()
    }

    private fun upsert(notes: MutableList<Note>, note: Note) {
        val index = notes.indexOfFirst { it.id == note.id }
        if (index >= 0) {
            notes[index] = note
        } else {
            notes.add(note)
        }
    }
}
