import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: NotesViewModel

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.96, green: 0.93, blue: 0.86), Color(red: 0.88, green: 0.96, blue: 0.93)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if viewModel.uiState.editor == nil {
                notesList
            } else {
                noteEditor
            }
        }
        .task {
            await viewModel.refresh()
        }
        .alert("Notes Sync", isPresented: alertBinding) {
            Button("Dismiss") {
                viewModel.dismissError()
            }
        } message: {
            Text(viewModel.uiState.errorMessage ?? "")
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.uiState.errorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.dismissError()
                }
            }
        )
    }

    private var notesList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroCard
                headerRow

                if viewModel.uiState.notes.isEmpty {
                    emptyStateCard
                } else {
                    VStack(spacing: 14) {
                        ForEach(viewModel.uiState.notes) { note in
                            noteCard(note)
                        }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 80)
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                viewModel.openNewNote()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.13, green: 0.28, blue: 0.42), Color(red: 0.18, green: 0.48, blue: 0.46)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Circle()
                    )
                    .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
            }
            .padding(20)
        }
    }

    private var noteEditor: some View {
        let editor = viewModel.uiState.editor ?? NoteEditorState()

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("Back") {
                        viewModel.closeEditor()
                    }

                    Spacer()

                    if editor.id != nil {
                        Button("Delete", role: .destructive) {
                            viewModel.deleteEditorNote()
                        }
                        .foregroundStyle(Color(red: 0.61, green: 0.20, blue: 0.20))
                    }

                    Button(editor.isSaving ? "Saving" : "Save") {
                        viewModel.saveEditor()
                    }
                    .disabled(editor.isSaving)
                }
                .font(.headline)

                Text(editor.id == nil ? "New note" : "Edit note")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 0.12, green: 0.16, blue: 0.20))

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Title", text: Binding(
                        get: { viewModel.uiState.editor?.title ?? "" },
                        set: { viewModel.updateEditorTitle($0) }
                    ))
                    .textInputAutocapitalization(.sentences)
                    .padding(14)
                    .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    ZStack(alignment: .topLeading) {
                        if (viewModel.uiState.editor?.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Write the detail you do not want to lose.")
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 20)
                        }

                        TextEditor(text: Binding(
                            get: { viewModel.uiState.editor?.body ?? "" },
                            set: { viewModel.updateEditorBody($0) }
                        ))
                        .frame(minHeight: 220)
                        .scrollContentBackground(.hidden)
                        .padding(10)
                        .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }

                if let message = viewModel.uiState.errorMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(Color(red: 0.63, green: 0.20, blue: 0.20))
                }
            }
            .padding(16)
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Notes")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.12, green: 0.16, blue: 0.20))

                    Text(viewModel.uiState.notes.isEmpty ? "Tap + to create your first note." : "\(viewModel.uiState.notes.count) saved notes")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                SyncStatusIndicator(
                    syncStatus: viewModel.uiState.syncStatus,
                    onSyncNow: {
                        Task {
                            await viewModel.syncNow()
                        }
                    },
                    enabled: !viewModel.uiState.isLoading && !viewModel.uiState.isSyncingNow
                )
            }
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 24, y: 12)
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text("Saved notes")
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.16, green: 0.21, blue: 0.28))

                Text(viewModel.uiState.isLoading ? "Loading local cache..." : "\(viewModel.uiState.notes.count) notes")
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private var emptyStateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No notes yet")
                .font(.headline)
            Text("Tap the plus button to start a new note. Notes are saved locally first and synced in the background.")
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func noteCard(_ note: Note) -> some View {
        Button {
            viewModel.openNote(note)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(note.title)
                            .font(.headline)
                            .foregroundStyle(Color(red: 0.14, green: 0.18, blue: 0.24))

                        Text(note.preview)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()
                }

                Text("Updated \(note.formattedUpdatedAt)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.04), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    ContentView(viewModel: NotesViewModel())
}