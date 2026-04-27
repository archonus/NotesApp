use notes_contract::{validate_create_request, validate_update_request, CreateNoteRequest, Note, UpdateNoteRequest, ValidationError};
use parking_lot::RwLock;
use std::collections::HashMap;
use std::sync::Arc;
use uuid::Uuid;

#[derive(Debug, Clone)]
pub enum StoreError {
    Validation(ValidationError),
    NotFound,
}

impl From<ValidationError> for StoreError {
    fn from(value: ValidationError) -> Self {
        Self::Validation(value)
    }
}

#[derive(Clone, Default)]
pub struct NotesStore {
    notes: Arc<RwLock<HashMap<Uuid, Note>>>,
}

impl NotesStore {
    pub fn list_notes(&self) -> Vec<Note> {
        let mut notes = self.notes.read().values().cloned().collect::<Vec<_>>();
        notes.sort_by(|left, right| {
            right
                .updated_at
                .cmp(&left.updated_at)
                .then_with(|| right.created_at.cmp(&left.created_at))
        });
        notes
    }

    pub fn get_note(&self, id: Uuid) -> Option<Note> {
        self.notes.read().get(&id).cloned()
    }

    pub fn create_note(&self, request: CreateNoteRequest) -> Result<Note, StoreError> {
        validate_create_request(&request)?;

        let timestamp = current_timestamp_millis();
        let note = Note {
            id: Uuid::new_v4(),
            title: request.title.trim().to_string(),
            body: request.body.trim().to_string(),
            created_at: timestamp,
            updated_at: timestamp,
        };

        self.notes.write().insert(note.id, note.clone());
        Ok(note)
    }

    pub fn update_note(&self, id: Uuid, request: UpdateNoteRequest) -> Result<Note, StoreError> {
        validate_update_request(&request)?;

        let mut notes = self.notes.write();
        let existing = notes.get_mut(&id).ok_or(StoreError::NotFound)?;

        if let Some(title) = request.title {
            existing.title = title.trim().to_string();
        }

        if let Some(body) = request.body {
            existing.body = body.trim().to_string();
        }

        existing.updated_at = current_timestamp_millis();
        Ok(existing.clone())
    }

    pub fn delete_note(&self, id: Uuid) -> Result<(), StoreError> {
        let removed = self.notes.write().remove(&id);
        if removed.is_none() {
            return Err(StoreError::NotFound);
        }

        Ok(())
    }
}

fn current_timestamp_millis() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn creates_lists_updates_and_deletes_notes() {
        let store = NotesStore::default();

        let created = store
            .create_note(CreateNoteRequest {
                title: "Daily note".into(),
                body: "Write one useful thing today".into(),
            })
            .expect("create note");

        assert_eq!(store.list_notes().len(), 1);
        assert_eq!(store.get_note(created.id).unwrap().title, "Daily note");

        let updated = store
            .update_note(
                created.id,
                UpdateNoteRequest {
                    title: Some("Updated note".into()),
                    body: None,
                },
            )
            .expect("update note");
        assert_eq!(updated.title, "Updated note");

        store.delete_note(created.id).expect("delete note");
        assert!(store.get_note(created.id).is_none());
    }
}
