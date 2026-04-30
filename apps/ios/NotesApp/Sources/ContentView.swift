import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: NotesViewModel

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.98, green: 0.94, blue: 0.88), Color(red: 0.93, green: 0.98, blue: 0.96)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroSection
                        composeCard
                        notesSection
                    }
                    .padding()
                }
            }
            .navigationTitle("Notes")
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await viewModel.refresh()
        }
        .alert("Notes Sync", isPresented: alertBinding, actions: {
            Button("Dismiss") {
                viewModel.alertMessage = nil
            }
        }, message: {
            Text(viewModel.alertMessage ?? "")
        })
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { viewModel.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.alertMessage = nil
                }
            }
        )
    }

    private var heroSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Capture ideas before they drift.")
                        .font(.system(size: 34, weight: .black, design: .rounded))
                        .foregroundStyle(Color(red: 0.12, green: 0.16, blue: 0.20))

                    Text("A lightweight notes app with a Rust backend and a local-first UI.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                SyncStatusIndicator(status: viewModel.syncStatus)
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

    private var composeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New note")
                .font(.headline)
                .foregroundStyle(Color(red: 0.16, green: 0.21, blue: 0.28))

            TextField("Title", text: $viewModel.draftTitle)
                .textInputAutocapitalization(.sentences)
                .padding(14)
                .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            ZStack(alignment: .topLeading) {
                if viewModel.draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Write the detail you do not want to lose.")
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 20)
                }

                TextEditor(text: $viewModel.draftBody)
                    .frame(minHeight: 140)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }

            Button(action: {
                Task {
                    await viewModel.createNote()
                }
            }) {
                HStack {
                    if viewModel.isSaving {
                        ProgressView()
                            .tint(.white)
                    }
                    Text(viewModel.isSaving ? "Saving" : "Save note")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .foregroundStyle(.white)
                .background(
                    LinearGradient(colors: [Color(red: 0.16, green: 0.28, blue: 0.42), Color(red: 0.22, green: 0.45, blue: 0.48)], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.canSave)
            .opacity(viewModel.canSave ? 1 : 0.55)
        }
        .padding(20)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 18, y: 10)
    }

    private var notesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Saved notes")
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.16, green: 0.21, blue: 0.28))

                Spacer()

                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Text("\(viewModel.notes.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            if viewModel.notes.isEmpty {
                emptyState
            } else {
                VStack(spacing: 14) {
                    ForEach(viewModel.notes) { note in
                        noteCard(note)
                    }
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No notes yet")
                .font(.headline)
            Text("Create the first one above. Notes are saved locally first and synced in the background.")
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func noteCard(_ note: Note) -> some View {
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

                Button("Delete") {
                    Task {
                        await viewModel.delete(note: note)
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color(red: 0.58, green: 0.16, blue: 0.18))
            }

            Text(note.updatedDate.formatted(date: .abbreviated, time: .shortened))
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
}

#Preview {
    ContentView(viewModel: NotesViewModel())
}
