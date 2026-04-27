package com.notesapp.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.DividerDefaults
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.notesapp.android.model.Note
import com.notesapp.android.viewmodel.NotesViewModel

@Composable
fun NotesRoute(viewModel: NotesViewModel = viewModel(factory = NotesViewModel.Factory)) {
    val state by viewModel.uiState.collectAsStateWithLifecycle()

    LaunchedEffect(state.errorMessage) {
        // Error text is shown inline, so no side-effect UI is needed here.
    }

    NotesScreen(
        state = state,
        onTitleChange = viewModel::updateDraftTitle,
        onBodyChange = viewModel::updateDraftBody,
        onSave = viewModel::createNote,
        onDelete = viewModel::deleteNote,
        onRefresh = viewModel::refresh,
        onDismissError = viewModel::dismissError,
    )
}

@Composable
fun NotesScreen(
    state: com.notesapp.android.viewmodel.NotesUiState,
    onTitleChange: (String) -> Unit,
    onBodyChange: (String) -> Unit,
    onSave: () -> Unit,
    onDelete: (String) -> Unit,
    onRefresh: () -> Unit,
    onDismissError: () -> Unit,
) {
    val background = Brush.linearGradient(
        colors = listOf(
            Color(0xFFF6EEDB),
            Color(0xFFE1F6F0),
        ),
    )

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(background)
            .statusBarsPadding(),
    ) {
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item {
                HeroCard()
            }
            item {
                ComposeCard(
                    title = state.draftTitle,
                    body = state.draftBody,
                    isSaving = state.isSaving,
                    onTitleChange = onTitleChange,
                    onBodyChange = onBodyChange,
                    onSave = onSave,
                )
            }
            item {
                NotesHeader(
                    count = state.notes.size,
                    isLoading = state.isLoading,
                    onRefresh = onRefresh,
                )
            }
            if (state.notes.isEmpty()) {
                item {
                    EmptyStateCard()
                }
            } else {
                items(state.notes, key = { it.id }) { note ->
                    NoteCard(note = note, onDelete = onDelete)
                }
            }
            state.errorMessage?.let { message ->
                item {
                    ErrorCard(message = message, onDismiss = onDismissError)
                }
            }
        }
    }
}

@Composable
private fun HeroCard() {
    ElevatedCard(
        colors = CardDefaults.elevatedCardColors(containerColor = Color.White.copy(alpha = 0.78f)),
        shape = RoundedCornerShape(28.dp),
        elevation = CardDefaults.elevatedCardElevation(defaultElevation = 6.dp),
    ) {
        Column(modifier = Modifier.padding(24.dp)) {
            Text(
                text = "Capture ideas before they drift.",
                style = MaterialTheme.typography.displaySmall,
                fontWeight = FontWeight.Black,
                color = Color(0xFF1F2933),
            )
            Spacer(modifier = Modifier.height(10.dp))
            Text(
                text = "Android view layer for the notes app, synced to the Rust backend.",
                style = MaterialTheme.typography.bodyMedium,
                color = Color(0xFF5B6470),
            )
        }
    }
}

@Composable
private fun ComposeCard(
    title: String,
    body: String,
    isSaving: Boolean,
    onTitleChange: (String) -> Unit,
    onBodyChange: (String) -> Unit,
    onSave: () -> Unit,
) {
    ElevatedCard(
        colors = CardDefaults.elevatedCardColors(containerColor = Color.White.copy(alpha = 0.82f)),
        shape = RoundedCornerShape(28.dp),
        elevation = CardDefaults.elevatedCardElevation(defaultElevation = 6.dp),
    ) {
        Column(modifier = Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(text = "New note", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            OutlinedTextField(
                value = title,
                onValueChange = onTitleChange,
                modifier = Modifier.fillMaxWidth(),
                label = { Text("Title") },
                singleLine = true,
            )
            OutlinedTextField(
                value = body,
                onValueChange = onBodyChange,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(160.dp),
                label = { Text("Body") },
            )
            Button(
                onClick = onSave,
                modifier = Modifier.fillMaxWidth(),
                enabled = !isSaving,
            ) {
                Text(if (isSaving) "Saving" else "Save note")
            }
        }
    }
}

@Composable
private fun NotesHeader(
    count: Int,
    isLoading: Boolean,
    onRefresh: () -> Unit,
) {
    Row(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.weight(1f)) {
            Text(text = "Saved notes", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            Text(text = if (isLoading) "Loading from backend..." else "$count notes", color = Color(0xFF5B6470))
        }
        TextButton(onClick = onRefresh) {
            Text(text = "Refresh")
        }
    }
}

@Composable
private fun EmptyStateCard() {
    Card(
        colors = CardDefaults.cardColors(containerColor = Color.White.copy(alpha = 0.7f)),
        shape = RoundedCornerShape(22.dp),
    ) {
        Column(modifier = Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(text = "No notes yet", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(
                text = "Create the first one above. The backend keeps notes in memory and the app refreshes from the network on launch.",
                color = Color(0xFF5B6470),
            )
        }
    }
}

@Composable
private fun NoteCard(
    note: Note,
    onDelete: (String) -> Unit,
) {
    Card(
        colors = CardDefaults.cardColors(containerColor = Color.White.copy(alpha = 0.84f)),
        shape = RoundedCornerShape(22.dp),
    ) {
        Column(modifier = Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(text = note.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                    Text(text = note.preview, color = Color(0xFF5B6470))
                }
                TextButton(onClick = { onDelete(note.id) }) {
                    Text(text = "Delete", color = Color(0xFF9D3C3C))
                }
            }
            Text(
                text = "Updated at ${note.updatedAt}",
                style = MaterialTheme.typography.labelSmall,
                color = Color(0xFF7A8591),
            )
        }
    }
}

@Composable
private fun ErrorCard(
    message: String,
    onDismiss: () -> Unit,
) {
    Card(
        colors = CardDefaults.cardColors(containerColor = Color(0xFFFFE8E8)),
        shape = RoundedCornerShape(20.dp),
    ) {
        Column(modifier = Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(text = "Sync issue", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(text = message, color = Color(0xFF7A2F2F))
            TextButton(onClick = onDismiss) {
                Text(text = "Dismiss")
            }
        }
    }
}

@Preview(showBackground = true)
@Composable
private fun NotesScreenPreview() {
    NotesScreen(
        state = com.notesapp.android.viewmodel.NotesUiState(
            notes = listOf(
                Note(
                    id = "preview-1",
                    title = "Launch notes",
                    body = "Ship the Android client",
                    createdAt = 0,
                    updatedAt = 0,
                ),
            ),
            draftTitle = "Idea",
            draftBody = "Try a different note layout",
        ),
        onTitleChange = {},
        onBodyChange = {},
        onSave = {},
        onDelete = {},
        onRefresh = {},
        onDismissError = {},
    )
}
