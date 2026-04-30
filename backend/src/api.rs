use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    routing::get,
    Json, Router,
};
use notes_contract::{ApiError, CreateNoteRequest, Note, NoteMetadata, UpdateNoteRequest};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::store::{NotesStore, StoreError};

#[derive(Clone)]
pub struct AppState {
    pub store: NotesStore,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NoteHistoryEntry {
    pub version: i32,
    pub note: Note,
}

impl AppState {
    pub fn new(store: NotesStore) -> Self {
        Self { store }
    }
}

pub fn router(state: AppState) -> Router {
    Router::new()
        .route("/healthz", get(healthz))
        .route("/api/notes", get(list_notes).post(create_note))
        .route("/api/notes/ids", get(list_note_ids))
        .route("/api/notes/metadata", get(list_notes_metadata))
        .route(
            "/api/notes/:id",
            get(get_note).put(update_note).delete(delete_note),
        )
        .route(
            "/api/notes/:id/history",
            get(get_note_history),
        )
        .with_state(state)
}

async fn healthz(State(state): State<AppState>) -> impl IntoResponse {
    let db_live = state.store.is_database_live();
    let status = if db_live { "ok" } else { "degraded" };
    let status_code = if db_live {
        StatusCode::OK
    } else {
        StatusCode::SERVICE_UNAVAILABLE
    };

    (
        status_code,
        Json(serde_json::json!({
            "status": status,
            "database": {
                "live": db_live
            }
        })),
    )
}

async fn list_notes(State(state): State<AppState>) -> Json<Vec<Note>> {
    Json(state.store.list_notes())
}

async fn list_note_ids(State(state): State<AppState>) -> Json<Vec<Uuid>> {
    Json(state.store.list_note_ids())
}

async fn list_notes_metadata(State(state): State<AppState>) -> Json<Vec<NoteMetadata>> {
    Json(state.store.list_notes_metadata())
}

async fn get_note(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> Result<Json<Note>, (StatusCode, Json<ApiError>)> {
    state
        .store
        .get_note(id)
        .map(Json)
        .ok_or_else(|| api_error(StatusCode::NOT_FOUND, "note not found"))
}

async fn create_note(
    State(state): State<AppState>,
    Json(payload): Json<CreateNoteRequest>,
) -> Result<(StatusCode, Json<Note>), (StatusCode, Json<ApiError>)> {
    state
        .store
        .create_note(payload)
        .map(|note| (StatusCode::CREATED, Json(note)))
        .map_err(map_store_error)
}

async fn update_note(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
    Json(payload): Json<UpdateNoteRequest>,
) -> Result<Json<Note>, (StatusCode, Json<ApiError>)> {
    // Extract last_sync_at for processing (do not persist it).
    let client_last_sync = payload.last_sync_at;
    if let Some(ts) = client_last_sync {
        // For now, we process it by logging; future merge logic can use this.
        eprintln!("update_note: received last_sync_at={} for note {}", ts, id);
    }

    state
        .store
        .update_note(id, payload)
        .map(Json)
        .map_err(map_store_error)
}

async fn delete_note(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> Result<StatusCode, (StatusCode, Json<ApiError>)> {
    state
        .store
        .delete_note(id)
        .map(|_| StatusCode::NO_CONTENT)
        .map_err(map_store_error)
}

async fn get_note_history(
    State(state): State<AppState>,
    Path(id): Path<Uuid>,
) -> Result<Json<Vec<NoteHistoryEntry>>, (StatusCode, Json<ApiError>)> {
    state
        .store
        .get_note_history(id)
        .map(|history| {
            let entries = history
                .into_iter()
                .map(|(version, note)| NoteHistoryEntry { version, note })
                .collect();
            Json(entries)
        })
        .map_err(map_store_error)
}

fn map_store_error(error: StoreError) -> (StatusCode, Json<ApiError>) {
    match error {
        StoreError::Validation(validation) => {
            api_error(StatusCode::BAD_REQUEST, validation.message().to_string())
        }
        StoreError::NotFound => api_error(StatusCode::NOT_FOUND, "note not found"),
        StoreError::Database(msg) => {
            api_error(StatusCode::INTERNAL_SERVER_ERROR, format!("database error: {}", msg))
        }
    }
}

fn api_error(status: StatusCode, message: impl Into<String>) -> (StatusCode, Json<ApiError>) {
    (
        status,
        Json(ApiError {
            error: message.into(),
        }),
    )
}

