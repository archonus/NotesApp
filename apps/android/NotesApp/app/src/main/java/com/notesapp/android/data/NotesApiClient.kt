package com.notesapp.android.data

import com.notesapp.android.model.ApiError
import com.notesapp.android.model.CreateNoteRequest
import com.notesapp.android.model.Note
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets

class NotesApiClient(
    private val baseUrl: String = "http://10.0.2.2:8080",
) {
    suspend fun fetchNotes(): List<Note> = java.util.concurrent.CompletableFuture.supplyAsync<List<Note>> {
        val connection = openConnection("api/notes")
        val response = connection.getResponseBody()
        parseNotes(response)
    }.join()

    suspend fun createNote(request: CreateNoteRequest): Note = java.util.concurrent.CompletableFuture.supplyAsync<Note> {
        val connection = openConnection("api/notes", "POST")
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json")
        OutputStreamWriter(connection.outputStream, StandardCharsets.UTF_8).use { writer ->
            writer.write(JSONObject().apply {
                put("title", request.title)
                put("body", request.body)
            }.toString())
        }
        parseNote(connection.getResponseBody())
    }.join()

    suspend fun deleteNote(id: String) = java.util.concurrent.CompletableFuture.runAsync {
        val connection = openConnection("api/notes/$id", "DELETE")
        connection.getResponseBody()
    }.join()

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
        val body = stream?.bufferedReader().use(BufferedReader::readText).orEmpty()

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

    private fun parseNote(payload: String): Note {
        val json = JSONObject(payload)
        return Note(
            id = json.getString("id"),
            title = json.getString("title"),
            body = json.getString("body"),
            createdAt = json.getLong("created_at"),
            updatedAt = json.getLong("updated_at"),
        )
    }
}

class NotesApiException(
    override val message: String,
    val statusCode: Int,
) : RuntimeException(message)
