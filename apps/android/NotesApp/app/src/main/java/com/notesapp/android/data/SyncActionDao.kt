package com.notesapp.android.data

import androidx.room.Dao
import androidx.room.Delete
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query

@Dao
interface SyncActionDao {
    @Query("SELECT * FROM sync_actions ORDER BY nextAttemptAt ASC")
    suspend fun getAllPendingActions(): List<SyncActionEntity>

    @Query("SELECT * FROM sync_actions WHERE noteId = :noteId AND actionType = :actionType LIMIT 1")
    suspend fun getAction(noteId: String, actionType: String): SyncActionEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertAction(action: SyncActionEntity)

    @Delete
    suspend fun deleteAction(action: SyncActionEntity)

    @Query("DELETE FROM sync_actions WHERE noteId = :noteId")
    suspend fun deleteActionsByNoteId(noteId: String)
}
