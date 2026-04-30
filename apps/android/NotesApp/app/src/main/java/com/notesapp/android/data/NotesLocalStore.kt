package com.notesapp.android.data

import android.content.Context
import com.notesapp.android.model.Note
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class NotesLocalStore(context: Context) {
    private val database = NotesDatabase.getInstance(context)
    private val noteDao = database.noteDao()

    suspend fun readNotes(): List<Note> = withContext(Dispatchers.IO) {
        noteDao.getAllNotes().map { it.toNote() }
    }

    suspend fun readNote(id: String): Note? = withContext(Dispatchers.IO) {
        noteDao.getNoteById(id)?.toNote()
    }

    suspend fun writeNotes(notes: List<Note>) = withContext(Dispatchers.IO) {
        // Clear existing notes and insert new ones
        // This maintains backward compatibility with the existing interface
        val existingIds = noteDao.getAllNotes().map { it.id }.toSet()
        val newIds = notes.map { it.id }.toSet()
        
        // Delete notes that are no longer in the list
        existingIds.subtract(newIds).forEach { id ->
            noteDao.deleteNoteById(id)
        }
        
        // Insert or update all notes
        notes.forEach { note ->
            noteDao.insertNote(note.toEntity())
        }
    }

    suspend fun createNote(note: Note) = withContext(Dispatchers.IO) {
        noteDao.insertNote(note.toEntity())
    }

    suspend fun updateNote(note: Note) = withContext(Dispatchers.IO) {
        noteDao.updateNote(note.toEntity())
    }

    suspend fun deleteNoteById(id: String) = withContext(Dispatchers.IO) {
        noteDao.deleteNoteById(id)
    }
}