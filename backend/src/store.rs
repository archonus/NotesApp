use notes_contract::{
    normalize_text, validate_create_request, validate_update_request, CreateNoteRequest, Note,
    UpdateNoteRequest, ValidationError,
};
use std::sync::Arc;
use uuid::Uuid;
use parking_lot::Mutex;

use crate::db::Database;

#[derive(Debug, Clone)]
pub enum StoreError {
    Validation(ValidationError),
    NotFound,
    Database(String),
}

impl From<ValidationError> for StoreError {
    fn from(value: ValidationError) -> Self {
        Self::Validation(value)
    }
}

impl From<anyhow::Error> for StoreError {
    fn from(err: anyhow::Error) -> Self {
        Self::Database(err.to_string())
    }
}

#[derive(Clone)]
pub struct NotesStore {
    db: Arc<Mutex<Database>>,
}

impl NotesStore {
    pub fn new(db: Database) -> Self {
        Self {
            db: Arc::new(Mutex::new(db)),
        }
    }

    pub fn list_notes(&self) -> Vec<Note> {
        let db = self.db.lock();
        db.list_notes()
            .unwrap_or_default()
    }

    pub fn list_note_ids(&self) -> Vec<Uuid> {
        let db = self.db.lock();
        db.list_note_ids()
            .unwrap_or_default()
    }

    pub fn list_notes_metadata(&self) -> Vec<notes_contract::NoteMetadata> {
        let db = self.db.lock();
        db.list_notes_metadata()
            .unwrap_or_default()
    }

    pub fn is_database_live(&self) -> bool {
        let db = self.db.lock();
        db.is_live().unwrap_or(false)
    }

    pub fn get_note(&self, id: Uuid) -> Option<Note> {
        let db = self.db.lock();
        db.get_note(id)
            .ok()
            .flatten()
    }

    pub fn create_note(&self, request: CreateNoteRequest) -> Result<Note, StoreError> {
        validate_create_request(&request)?;

        let timestamp = current_timestamp_millis();
        let note = Note {
            id: request.id.unwrap_or_else(Uuid::new_v4),
            title: request.title.trim().to_string(),
            body: request.body.trim().to_string(),
            created_at: timestamp,
            updated_at: timestamp,
        };

        let db = self.db.lock();
        let version_id = db.create_note(note.clone())?;
        db.insert_note_version_snapshot(version_id, &note)?;
        Ok(note)
    }

    pub fn update_note(&self, id: Uuid, request: UpdateNoteRequest) -> Result<Note, StoreError> {
        validate_update_request(&request)?;

        let db = self.db.lock();
        let existing = db.get_note(id)?
            .ok_or(StoreError::NotFound)?;

        let normalized_title = request.title.as_deref().map(normalize_text);
        let normalized_body = request.body.as_deref().map(normalize_text);
        let previous = existing.clone();

        let next_title;
        let next_body;

        if should_three_way_merge(request.last_sync_at, existing.updated_at) {
            let base = db
                .get_note_at_or_before(id, request.last_sync_at.unwrap_or(existing.updated_at))?
                .unwrap_or_else(|| existing.clone());

            next_title = match normalized_title {
                Some(client_title) => merge_text(
                    &base.title,
                    &existing.title,
                    &client_title,
                    "title",
                )?,
                None => existing.title.clone(),
            };

            next_body = match normalized_body {
                Some(client_body) => merge_text(
                    &base.body,
                    &existing.body,
                    &client_body,
                    "body",
                )?,
                None => existing.body.clone(),
            };
        } else {
            // Fast-forward path: client is up to date (or has no sync baseline), so apply client values directly.
            next_title = normalized_title.unwrap_or(existing.title.clone());
            next_body = normalized_body.unwrap_or(existing.body.clone());
        }

        let updated = Note {
            id: existing.id,
            title: next_title,
            body: next_body,
            created_at: existing.created_at,
            updated_at: current_timestamp_millis(),
        };

        let title_diff = diff_if_changed(&previous.title, &updated.title);
        let body_diff = diff_if_changed(&previous.body, &updated.body);

        let version_id = db.update_note(id, updated.clone(), title_diff, body_diff)?;
        db.insert_note_version_snapshot(version_id, &updated)?;
        Ok(updated)
    }

    pub fn delete_note(&self, id: Uuid) -> Result<(), StoreError> {
        let db = self.db.lock();
        db.get_note(id)?
            .ok_or(StoreError::NotFound)?;
        db.delete_note(id)?;
        Ok(())
    }

    pub fn get_note_history(&self, id: Uuid) -> Result<Vec<(i32, Note)>, StoreError> {
        let db = self.db.lock();
        Ok(db.get_note_history(id)?)
    }
}

impl Default for NotesStore {
    fn default() -> Self {
        let db = Database::new(":memory:").expect("failed to create in-memory database");
        Self::new(db)
    }
}

fn current_timestamp_millis() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

fn should_three_way_merge(client_last_sync_at: Option<i64>, server_updated_at: i64) -> bool {
    matches!(client_last_sync_at, Some(sync_at) if sync_at < server_updated_at)
}

fn merge_text(base: &str, server: &str, client: &str, field_name: &str) -> Result<String, StoreError> {
    diffy::merge(base, server, client).map_err(|_| {
        StoreError::Validation(ValidationError::new(format!(
            "automatic merge failed for {}; refresh and retry",
            field_name
        )))
    })
}

fn diff_if_changed(previous: &str, next: &str) -> Option<String> {
    if previous == next {
        None
    } else {
        Some(diffy::create_patch(previous, next).to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{thread, time::Duration};

    fn create_test_store() -> NotesStore {
        use crate::db::Database;
        let db = Database::new(":memory:").expect("failed to create in-memory database");
        NotesStore::new(db)
    }

    #[test]
    fn creates_lists_updates_and_deletes_notes() {

        let store = create_test_store();

        let created = store
            .create_note(CreateNoteRequest {
                id: None,
                title: "Daily note".into(),
                body: "Write one useful thing today".into(),
            })
            .expect("create note");

        assert_eq!(store.list_notes().len(), 1);
        assert_eq!(store.list_note_ids().len(), 1);
        assert_eq!(store.get_note(created.id).unwrap().title, "Daily note");

        let updated = store
            .update_note(
                created.id,
                UpdateNoteRequest {
                    title: Some("Updated note".into()),
                    body: None,
                    last_sync_at: None,
                },
            )
            .expect("update note");
        assert_eq!(updated.title, "Updated note");

        store.delete_note(created.id).expect("delete note");
        assert!(store.get_note(created.id).is_none());
        assert!(store.list_note_ids().is_empty());
    }

    #[test]
    fn tracks_note_history() {
        let store = create_test_store();

        let note = store
            .create_note(CreateNoteRequest {
                id: None,
                title: "First version".into(),
                body: "Initial content".into(),
            })
            .expect("create note");

        store
            .update_note(
                note.id,
                UpdateNoteRequest {
                    title: Some("Second version".into()),
                    body: None,
                    last_sync_at: None,
                },
            )
            .expect("first update");

        store
            .update_note(
                note.id,
                UpdateNoteRequest {
                    title: None,
                    body: Some("Updated content".into()),
                    last_sync_at: None,
                },
            )
            .expect("second update");

        let history = store.get_note_history(note.id).expect("get history");
        assert_eq!(history.len(), 3); // Creation + 2 updates
    }

    #[test]
    fn performs_three_way_merge_for_stale_clients() {
        let store = create_test_store();

        let created = store
            .create_note(CreateNoteRequest {
                id: None,
                title: "Merge test".into(),
                body: "alpha\nbeta".into(),
            })
            .expect("create note");

        let client_last_sync = created.updated_at;
        thread::sleep(Duration::from_millis(2));

        store
            .update_note(
                created.id,
                UpdateNoteRequest {
                    title: None,
                    body: Some("alpha-server\nbeta".into()),
                    last_sync_at: None,
                },
            )
            .expect("server update");

        let merged = store
            .update_note(
                created.id,
                UpdateNoteRequest {
                    title: None,
                    body: Some("alpha\nbeta-client".into()),
                    last_sync_at: Some(client_last_sync),
                },
            )
            .expect("merged update");

        assert_eq!(merged.body, "alpha-server\nbeta-client");
    }

    #[test]
    fn fast_forwards_when_client_is_current() {
        let store = create_test_store();

        let created = store
            .create_note(CreateNoteRequest {
                id: None,
                title: "Fast forward".into(),
                body: "original".into(),
            })
            .expect("create note");

        let updated = store
            .update_note(
                created.id,
                UpdateNoteRequest {
                    title: None,
                    body: Some("client overwrite".into()),
                    last_sync_at: Some(created.updated_at),
                },
            )
            .expect("fast-forward update");

        assert_eq!(updated.body, "client overwrite");
    }
}
