package com.notesapp.android.data

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Transaction
import androidx.room.Update

@Dao
interface NoteDao {
    @Transaction
    @Query("SELECT * FROM note_metadata ORDER BY updatedAt DESC, createdAt DESC")
    suspend fun getAllNotesWithContent(): List<NoteWithContent>

    @Query("SELECT * FROM note_metadata ORDER BY updatedAt DESC, createdAt DESC")
    suspend fun getAllMetadata(): List<NoteMetadataEntity>

    @Transaction
    @Query("SELECT * FROM note_metadata WHERE id = :id")
    suspend fun getNoteWithContentById(id: String): NoteWithContent?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertMetadata(metadata: NoteMetadataEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insertContent(content: NoteContentEntity)

    @Transaction
    suspend fun insertNote(metadata: NoteMetadataEntity, content: NoteContentEntity) {
        insertMetadata(metadata)
        insertContent(content)
    }

    @Update
    suspend fun updateMetadata(metadata: NoteMetadataEntity)

    @Update
    suspend fun updateContent(content: NoteContentEntity)

    @Transaction
    suspend fun updateNote(metadata: NoteMetadataEntity, content: NoteContentEntity) {
        updateMetadata(metadata)
        updateContent(content)
    }

    @Query("DELETE FROM note_metadata WHERE id = :id")
    suspend fun deleteMetadataById(id: String)

    @Query("DELETE FROM note_content WHERE id = :id")
    suspend fun deleteContentById(id: String)

    @Transaction
    suspend fun deleteNoteById(id: String) {
        deleteContentById(id)
        deleteMetadataById(id)
    }
}
