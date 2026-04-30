package com.notesapp.android.data

import android.content.Context
import com.notesapp.android.model.Note
import com.notesapp.android.model.NoteMetadata
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class NotesLocalStore(context: Context) {
    private val database = NotesDatabase.getInstance(context)
    private val noteDao = database.noteDao()
    private val syncActionDao = database.syncActionDao()

    suspend fun readNotes(): List<Note> = withContext(Dispatchers.IO) {
        noteDao.getAllNotesWithContent().map { it.toNote() }
    }

    suspend fun readNotesMetadata(): List<NoteMetadata> = withContext(Dispatchers.IO) {
        noteDao.getAllMetadata().map { it.toNoteMetadata() }
    }

    suspend fun readNote(id: String): Note? = withContext(Dispatchers.IO) {
        noteDao.getNoteWithContentById(id)?.toNote()
    }

    suspend fun writeNotes(notes: List<Note>) = withContext(Dispatchers.IO) {
        // This maintains backward compatibility with the existing interface
        val existingIds = noteDao.getAllMetadata().map { it.id }.toSet()
        val newIds = notes.map { it.id }.toSet()
        
        // Delete notes that are no longer in the list
        existingIds.subtract(newIds).forEach { id ->
            noteDao.deleteNoteById(id)
        }
        
        // Insert or update all notes
        notes.forEach { note ->
            noteDao.insertNote(note.toMetadataEntity(), note.toContentEntity())
        }
    }

    suspend fun createNote(note: Note) = withContext(Dispatchers.IO) {
        noteDao.insertNote(note.toMetadataEntity(), note.toContentEntity())
    }

    suspend fun updateNote(note: Note) = withContext(Dispatchers.IO) {
        noteDao.updateNote(note.toMetadataEntity(), note.toContentEntity())
    }

    suspend fun deleteNoteById(id: String) = withContext(Dispatchers.IO) {
        noteDao.deleteNoteById(id)
    }

    suspend fun getPendingSyncActions(): List<SyncActionEntity> = withContext(Dispatchers.IO) {
        syncActionDao.getAllPendingActions()
    }

    suspend fun recordFailedSyncAction(noteId: String, type: String) = withContext(Dispatchers.IO) {
        val existing = syncActionDao.getAction(noteId, type)
        val attempts = (existing?.attempts ?: 0) + 1
        // Exponential backoff: 2^attempts * 1000ms
        val backoffMillis = Math.min(Math.pow(2.0, attempts.toDouble()).toLong() * 1000L, 3600000L) // Max 1 hour
        val now = System.currentTimeMillis()
        
        val action = SyncActionEntity(
            id = existing?.id ?: 0,
            noteId = noteId,
            actionType = type,
            attempts = attempts,
            lastAttemptAt = now,
            nextAttemptAt = now + backoffMillis
        )
        syncActionDao.upsertAction(action)
    }

    suspend fun clearSyncAction(noteId: String, type: String) = withContext(Dispatchers.IO) {
        syncActionDao.getAction(noteId, type)?.let {
            syncActionDao.deleteAction(it)
        }
    }

    suspend fun clearAllSyncActionsForNote(noteId: String) = withContext(Dispatchers.IO) {
        syncActionDao.deleteActionsByNoteId(noteId)
    }
}
