use serde::{Deserialize, Serialize};
use std::error::Error;
use std::fmt::{Display, Formatter};
use uuid::Uuid;

pub const MAX_TITLE_LENGTH: usize = 120;
pub const MAX_BODY_LENGTH: usize = 10_000;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct Note {
    pub id: Uuid,
    pub title: String,
    pub body: String,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NoteMetadata {
    pub id: Uuid,
    pub title: String,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CreateNoteRequest {
    #[serde(default)]
    pub id: Option<Uuid>,
    pub title: String,
    pub body: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UpdateNoteRequest {
    pub title: Option<String>,
    pub body: Option<String>,
    #[serde(default)]
    pub last_sync_at: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ApiError {
    pub error: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidationError {
    message: String,
}

impl ValidationError {
    pub fn new(message: impl Into<String>) -> Self {
        Self {
            message: message.into(),
        }
    }

    pub fn message(&self) -> &str {
        &self.message
    }
}

impl Display for ValidationError {
    fn fmt(&self, f: &mut Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl Error for ValidationError {}

pub fn normalize_text(value: impl AsRef<str>) -> String {
    value.as_ref().trim().to_string()
}

pub fn validate_create_request(request: &CreateNoteRequest) -> Result<(), ValidationError> {
    let title = normalize_text(&request.title);
    let body = normalize_text(&request.body);

    if title.is_empty() {
        return Err(ValidationError::new("title must not be empty"));
    }

    if title.len() > MAX_TITLE_LENGTH {
        return Err(ValidationError::new("title is too long"));
    }

    if body.is_empty() {
        return Err(ValidationError::new("body must not be empty"));
    }

    if body.len() > MAX_BODY_LENGTH {
        return Err(ValidationError::new("body is too long"));
    }

    Ok(())
}

pub fn validate_update_request(request: &UpdateNoteRequest) -> Result<(), ValidationError> {
    let title = request.title.as_deref().map(normalize_text);
    let body = request.body.as_deref().map(normalize_text);

    if title.as_ref().map_or(true, |value| value.is_empty())
        && body.as_ref().map_or(true, |value| value.is_empty())
    {
        return Err(ValidationError::new("update must include a title or body"));
    }

    if let Some(title) = title.as_ref() {
        if title.is_empty() {
            return Err(ValidationError::new("title must not be empty"));
        }
        if title.len() > MAX_TITLE_LENGTH {
            return Err(ValidationError::new("title is too long"));
        }
    }

    if let Some(body) = body.as_ref() {
        if body.is_empty() {
            return Err(ValidationError::new("body must not be empty"));
        }
        if body.len() > MAX_BODY_LENGTH {
            return Err(ValidationError::new("body is too long"));
        }
    }

    Ok(())
}

pub fn note_preview(body: &str, limit: usize) -> String {
    let normalized = normalize_text(body);
    if normalized.len() <= limit {
        return normalized;
    }

    let mut preview = normalized.chars().take(limit.saturating_sub(1)).collect::<String>();
    preview.push('…');
    preview
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trims_preview_and_adds_ellipsis_when_needed() {
        assert_eq!(note_preview("   hello world   ", 20), "hello world");
        assert_eq!(note_preview("abcdefghij", 5), "abcd…");
    }

    #[test]
    fn validates_create_and_update_requests() {
        let create = CreateNoteRequest {
            id: None,
            title: "  Grocery list  ".into(),
            body: "  milk, eggs  ".into(),
        };
        assert!(validate_create_request(&create).is_ok());

        let invalid = CreateNoteRequest {
            id: None,
            title: "   ".into(),
            body: "content".into(),
        };
        assert!(validate_create_request(&invalid).is_err());

        let update = UpdateNoteRequest {
            title: Some("Updated".into()),
            body: None,
            last_sync_at: None,
        };
        assert!(validate_update_request(&update).is_ok());

        let empty_update = UpdateNoteRequest {
            title: None,
            body: None,
            last_sync_at: None,
        };
        assert!(validate_update_request(&empty_update).is_err());
    }
}
