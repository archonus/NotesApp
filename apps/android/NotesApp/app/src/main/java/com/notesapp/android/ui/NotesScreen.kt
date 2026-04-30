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
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ElevatedCard
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel as composeViewModel
import com.notesapp.android.model.Note
import com.notesapp.android.viewmodel.NoteEditorState
import com.notesapp.android.viewmodel.NotesUiState
import com.notesapp.android.viewmodel.NotesViewModel

import com.notesapp.android.viewmodel.SyncStatus
@Composable
fun NotesRoute(
    providedViewModel: NotesViewModel? = null,
) {
    val context = LocalContext.current.applicationContext
    val viewModel = providedViewModel ?: composeViewModel(factory = NotesViewModel.Factory(context))
    val state by viewModel.uiState.collectAsStateWithLifecycle()

    NotesScreen(
        state = state,
        onAddNote = viewModel::openNewNote,
        onNoteClick = viewModel::openNote,
        onSyncNow = viewModel::syncNow,
        onTitleChange = viewModel::updateEditorTitle,
        onBodyChange = viewModel::updateEditorBody,
        onSave = viewModel::saveEditor,
        onDelete = viewModel::deleteEditorNote,
        onCloseEditor = viewModel::closeEditor,
        onDismissError = viewModel::dismissError,
    )
}

@Composable
fun NotesScreen(
    state: NotesUiState,
    onAddNote: () -> Unit,
    onNoteClick: (Note) -> Unit,
    onSyncNow: () -> Unit,
    onTitleChange: (String) -> Unit,
    onBodyChange: (String) -> Unit,
    onSave: () -> Unit,
    onDelete: () -> Unit,
    onCloseEditor: () -> Unit,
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
        if (state.editor == null) {
            NotesListScreen(
                state = state,
                onAddNote = onAddNote,
                onNoteClick = onNoteClick,
                onSyncNow = onSyncNow,
                onDismissError = onDismissError,
            )
        } else {
            NoteEditorScreen(
                state = state.editor,
                errorMessage = state.errorMessage,
                onTitleChange = onTitleChange,
                onBodyChange = onBodyChange,
                onSave = onSave,
                onDelete = onDelete,
                onCloseEditor = onCloseEditor,
                onDismissError = onDismissError,
            )
        }
    }
}

@Composable
private fun NotesListScreen(
    state: NotesUiState,
    onAddNote: () -> Unit,
    onNoteClick: (Note) -> Unit,
    onSyncNow: () -> Unit,
    onDismissError: () -> Unit,
) {
    val snackbarHostState = remember { SnackbarHostState() }

    LaunchedEffect(state.errorMessage) {
        state.errorMessage?.let { message ->
            snackbarHostState.showSnackbar(message)
            onDismissError()
        }
    }

    Scaffold(
        containerColor = Color.Transparent,
        snackbarHost = { SnackbarHost(snackbarHostState) },
        floatingActionButton = {
            FloatingActionButton(onClick = onAddNote) {
                Text(text = "+", style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Bold)
            }
        },
    ) { paddingValues ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(paddingValues)
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item {
                HeroCard(count = state.notes.size)
            }
            item {
                NotesHeader(
                    count = state.notes.size,
                    isLoading = state.isLoading,
                    isSyncingNow = state.isSyncingNow,
                    syncStatus = state.syncStatus,
                    onSyncNow = onSyncNow,
                )
            }
            if (state.notes.isEmpty()) {
                item {
                    EmptyStateCard()
                }
            } else {
                items(state.notes, key = { it.id }) { note ->
                    NoteCard(note = note, onClick = { onNoteClick(note) })
                }
            }
        }
    }
}

@Composable
private fun NoteEditorScreen(
    state: NoteEditorState,
    errorMessage: String?,
    onTitleChange: (String) -> Unit,
    onBodyChange: (String) -> Unit,
    onSave: () -> Unit,
    onDelete: () -> Unit,
    onCloseEditor: () -> Unit,
    onDismissError: () -> Unit,
) {
    val snackbarHostState = remember { SnackbarHostState() }

    LaunchedEffect(errorMessage) {
        errorMessage?.let { message ->
            snackbarHostState.showSnackbar(message)
            onDismissError()
        }
    }

    Scaffold(
        containerColor = Color.Transparent,
        snackbarHost = { SnackbarHost(snackbarHostState) },
        topBar = {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                TextButton(onClick = onCloseEditor) {
                    Text("Back")
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (state.id != null) {
                        TextButton(onClick = onDelete) {
                            Text("Delete", color = Color(0xFF9D3C3C))
                        }
                    }
                    TextButton(onClick = onSave, enabled = !state.isSaving) {
                        Text(if (state.isSaving) "Saving" else "Save")
                    }
                }
            }
        },
    ) { paddingValues ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(paddingValues)
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Text(
                text = if (state.id == null) "New note" else "Edit note",
                style = MaterialTheme.typography.displaySmall,
                fontWeight = FontWeight.Black,
                color = Color(0xFF1F2933),
            )
            OutlinedTextField(
                value = state.title,
                onValueChange = onTitleChange,
                modifier = Modifier.fillMaxWidth(),
                label = { Text("Title") },
                singleLine = true,
            )
            OutlinedTextField(
                value = state.body,
                onValueChange = onBodyChange,
                modifier = Modifier
                    .fillMaxWidth()
                    .height(320.dp),
                label = { Text("Note") },
            )
        }
    }
}

@Composable
private fun HeroCard(count: Int) {
    ElevatedCard(
        colors = CardDefaults.elevatedCardColors(containerColor = Color.White.copy(alpha = 0.78f)),
        shape = RoundedCornerShape(28.dp),
        elevation = CardDefaults.elevatedCardElevation(defaultElevation = 6.dp),
    ) {
        Column(modifier = Modifier.padding(24.dp)) {
            Text(
                text = "Notes",
                style = MaterialTheme.typography.displaySmall,
                fontWeight = FontWeight.Black,
                color = Color(0xFF1F2933),
            )
            Spacer(modifier = Modifier.height(10.dp))
            Text(
                text = if (count == 0) "Tap + to create your first note." else "$count saved notes",
                style = MaterialTheme.typography.bodyMedium,
                color = Color(0xFF5B6470),
            )
        }
    }
}

@Composable
private fun NotesHeader(
    count: Int,
    isLoading: Boolean,
    isSyncingNow: Boolean,
    syncStatus: SyncStatus,
    onSyncNow: () -> Unit,
) {
    Row(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.weight(1f)) {
            Text(text = "Saved notes", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            Text(text = if (isLoading) "Loading local cache..." else "$count notes", color = Color(0xFF5B6470))
            SyncStatusIndicator(syncStatus = syncStatus)
        }
        TextButton(onClick = onSyncNow, enabled = !isSyncingNow && !isLoading) {
            Text(if (isSyncingNow) "Syncing..." else "Sync now")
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
                text = "Tap the plus button to start a new note. Notes are saved locally first and synced in the background.",
                color = Color(0xFF5B6470),
            )
        }
    }
}

@Composable
private fun NoteCard(
    note: Note,
    onClick: () -> Unit,
) {
    Card(
        onClick = onClick,
        colors = CardDefaults.cardColors(containerColor = Color.White.copy(alpha = 0.84f)),
        shape = RoundedCornerShape(22.dp),
    ) {
        Column(modifier = Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(text = note.title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            Text(text = note.preview, color = Color(0xFF5B6470))
            Text(
                text = "Updated ${note.formattedUpdatedAt}",
                style = MaterialTheme.typography.labelSmall,
                color = Color(0xFF7A8591),
            )
        }
    }
}

@Preview(showBackground = true)
@Composable
private fun NotesScreenPreview() {
    NotesScreen(
        state = NotesUiState(
            notes = listOf(
                Note(
                    id = "preview-1",
                    title = "Launch notes",
                    body = "Ship the Android client",
                    createdAt = System.currentTimeMillis(),
                    updatedAt = System.currentTimeMillis(),
                ),
            ),
        ),
        onAddNote = {},
        onNoteClick = {},
        onSyncNow = {},
        onTitleChange = {},
        onBodyChange = {},
        onSave = {},
        onDelete = {},
        onCloseEditor = {},
        onDismissError = {},
    )
}
