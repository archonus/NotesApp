package com.notesapp.android.data

import com.notesapp.android.BuildConfig
import com.notesapp.android.model.CreateNoteRequest
import com.notesapp.android.model.Note
import com.notesapp.android.model.NoteMetadata
import com.notesapp.android.model.UpdateNoteRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets

class NotesApiClient(
    private val baseUrl: String = BuildConfig.BACKEND_URL,
) {

    suspend fun getNotesMetadata(): List<NoteMetadata> = withContext(Dispatchers.IO) {
        val connection = openConnection("api/notes/metadata")
        parseNotesMetadata(connection.getResponseBody())
    }

    suspend fun getNote(id: String): Note = withContext(Dispatchers.IO) {
        val connection = openConnection("api/notes/$id")
        parseNote(connection.getResponseBody())
    }

    suspend fun createNote(request: CreateNoteRequest): Note = withContext(Dispatchers.IO) {
        val connection = openConnection("api/notes", "POST")
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json")
        OutputStreamWriter(connection.outputStream, StandardCharsets.UTF_8).use { writer ->
            writer.write(
                JSONObject().apply {
                    request.id?.let { put("id", it) }
                    put("title", request.title)
                    put("body", request.body)
                }.toString(),
            )
        }
        parseNote(connection.getResponseBody())
    }

    suspend fun updateNote(id: String, request: UpdateNoteRequest): Note = withContext(Dispatchers.IO) {
        val connection = openConnection("api/notes/$id", "PUT")
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json")
        OutputStreamWriter(connection.outputStream, StandardCharsets.UTF_8).use { writer ->
            writer.write(
                JSONObject().apply {
                    put("title", request.title)
                    put("body", request.body)
                    request.lastSyncAt?.let { put("last_sync_at", it) }
                }.toString(),
            )
        }
        parseNote(connection.getResponseBody())
    }

    suspend fun deleteNote(id: String) = withContext(Dispatchers.IO) {
        val connection = openConnection("api/notes/$id", "DELETE")
        connection.getResponseBody()
    }

    private fun openConnection(path: String, method: String = "GET"): HttpURLConnection {
        val connection = URL("$baseUrl/$path").openConnection() as HttpURLConnection
        connection.requestMethod = method
        connection.setRequestProperty("Accept", "application/json")
        connection.connectTimeout = 5000
        connection.readTimeout = 5000
        return connection
    }

    private fun HttpURLConnection.getResponseBody(): String {
        val responseCode = responseCode
        val stream = if (responseCode in 200..299) inputStream else errorStream
        val body = stream?.bufferedReader()?.use { it.readText() }.orEmpty()

        if (responseCode !in 200..299) {
            val message = runCatching {
                JSONObject(body).optString("error", "Unexpected backend error")
            }.getOrDefault("Unexpected backend error")
            throw NotesApiException(message, responseCode)
        }

        disconnect()
        return body
    }

    private fun parseNotes(payload: String): List<Note> {
        val array = JSONArray(payload)
        return buildList(array.length()) {
            for (index in 0 until array.length()) {
                add(parseNote(array.getJSONObject(index).toString()))
            }
        }
    }

    private fun parseNotesMetadata(payload: String): List<NoteMetadata> {
        val array = JSONArray(payload)
        return buildList(array.length()) {
            for (index in 0 until array.length()) {
                add(parseNoteMetadata(array.getJSONObject(index).toString()))
            }
        }
    }

    private fun parseNote(payload: String): Note {
        val json = JSONObject(payload)
        return Note(
            id = json.getString("id"),
            title = json.getString("title"),
            body = json.getString("body"),
            createdAt = json.getLong("created_at"),
            updatedAt = json.getLong("updated_at"),
            lastSyncedAt = json.getLong("updated_at"),
        )
    }

    private fun parseNoteMetadata(payload: String): NoteMetadata {
        val json = JSONObject(payload)
        return NoteMetadata(
            id = json.getString("id"),
            title = json.getString("title"),
            createdAt = json.getLong("created_at"),
            updatedAt = json.getLong("updated_at"),
        )
    }
}

class NotesApiException(
    override val message: String,
    val statusCode: Int,
) : RuntimeException(message)
