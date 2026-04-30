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

    private val _syncStatus = MutableStateFlow<SyncStatus>(SyncStatus.Unsynced)
    val syncStatus: StateFlow<SyncStatus> = _syncStatus.asStateFlow()

    suspend fun loadNotes(): List<Note> {
        val notes = localStore.readNotes().sortedByDescending { it.updatedAt }
        computeSyncStatus(notes)
        return notes
    }

    suspend fun saveNote(noteId: String?, title: String, body: String): List<Note> = withContext(Dispatchers.IO) {
        val timestamp = System.currentTimeMillis()
        val existing = noteId?.let { localStore.readNote(it) }
        val note = Note(
            id = existing?.id ?: noteId ?: newNoteId(),
            title = title.trim(),
            body = body.trim(),
            createdAt = existing?.createdAt ?: timestamp,
            updatedAt = timestamp,
        )

        localStore.createNote(note)

        _syncStatus.value = SyncStatus.Syncing
        when (val syncResult = syncNote(note)) {
            is SyncResult.Success -> {
                if (syncResult.note != null) {
                    localStore.createNote(syncResult.note)
                }
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        loadNotes()
    }

    suspend fun deleteNote(noteId: String): List<Note> = withContext(Dispatchers.IO) {
        localStore.deleteNoteById(noteId)

        _syncStatus.value = SyncStatus.Syncing

        when (val syncResult = syncDelete(noteId)) {
            is SyncResult.Success -> {
                _syncStatus.value = SyncStatus.Synced
            }

            is SyncResult.Failure -> {
                _syncStatus.value = SyncStatus.Failed(syncResult.errorMessage)
            }
        }

        loadNotes()
    }

    suspend fun syncNotes(notes: List<Note>) = withContext(Dispatchers.IO) {
        _syncStatus.value = SyncStatus.Syncing
        val refreshed = notes.toMutableList()
        val errors = mutableListOf<String>()
        var changed = false
        val remoteNoteIds = runCatching {
            client.getNotesMetadata().map { it.id }.toSet()
        }.getOrElse {
            emptySet()
        }

        for (note in notes) {
            when (val syncResult = if (remoteNoteIds.isEmpty()) {
                syncNote(note)
            } else {
                syncNote(note, remoteNoteIds)
            }) {
                is SyncResult.Success -> {
                    if (syncResult.note != null) {
                        // Use backend-updated timestamp as lastSyncedAt; fall back to existing note's value
                        val serverUpdated = syncResult.note.updatedAt
                        val lastSynced = if (serverUpdated > 0L) serverUpdated else note.lastSyncedAt
                        val noteWithSync = syncResult.note.copy(lastSyncedAt = lastSynced)
                        upsert(refreshed, noteWithSync)
                        // persist per-note last sync
                        localStore.updateNote(noteWithSync)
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
                    lastSyncAt = note.lastSyncedAt,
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

    private suspend fun syncNote(note: Note, remoteNoteIds: Set<String>): SyncResult {
        return if (remoteNoteIds.contains(note.id)) {
            runCatching {
                client.updateNote(
                    note.id,
                    UpdateNoteRequest(
                        title = note.title,
                        body = note.body,
                        lastSyncAt = note.lastSyncedAt,
                    ),
                )
            }.fold(
                onSuccess = { synced -> SyncResult.Success(synced) },
                onFailure = { error -> SyncResult.Failure(error.message ?: "Failed to sync note") },
            )
        } else {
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
                onFailure = { error -> SyncResult.Failure(error.message ?: "Failed to sync note") },
            )
        }
    }

    private fun computeSyncStatus(notes: List<Note>) {
        // A note is considered unsynced when its local `updatedAt` is newer than its `lastSyncedAt`.
        val hasUnsynced = notes.any { note ->
            val last = note.lastSyncedAt ?: 0L
            note.updatedAt > last
        }
        _syncStatus.value = if (hasUnsynced) SyncStatus.Unsynced else SyncStatus.Synced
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
