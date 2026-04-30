use anyhow::Result;
use rusqlite::{Connection, OptionalExtension, params};
use uuid::Uuid;

use notes_contract::Note;

pub struct Database {
    conn: Connection,
}

impl Database {
    pub fn new(path: &str) -> Result<Self> {
        let conn = Connection::open(path)?;
        let db = Self { conn };
        db.init_schema()?;
        Ok(db)
    }

    fn init_schema(&self) -> Result<()> {
        self.conn.execute_batch(
            "
            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS note_contents (
                note_id TEXT PRIMARY KEY,
                body TEXT NOT NULL,
                FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE
            );

            CREATE TABLE IF NOT EXISTS note_versions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                note_id TEXT NOT NULL,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                version_number INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE,
                UNIQUE (note_id, version_number)
            );

            CREATE INDEX IF NOT EXISTS idx_note_versions_note_id 
                ON note_versions(note_id);
            CREATE INDEX IF NOT EXISTS idx_note_versions_created_at 
                ON note_versions(created_at);
            ",
        )?;
        Ok(())
    }

    pub fn is_live(&self) -> Result<bool> {
        let probe: i64 = self.conn.query_row("SELECT 1", [], |row| row.get(0))?;
        Ok(probe == 1)
    }

    pub fn list_notes(&self) -> Result<Vec<Note>> {
        let mut stmt = self.conn.prepare(
            "
            SELECT n.id, n.title, c.body, n.created_at, n.updated_at
            FROM notes n
            INNER JOIN note_contents c ON c.note_id = n.id
            ORDER BY n.updated_at DESC, n.created_at DESC
            "
        )?;
        
        let notes = stmt.query_map([], |row| {
            Ok(Note {
                id: Uuid::parse_str(&row.get::<_, String>(0)?).unwrap(),
                title: row.get(1)?,
                body: row.get(2)?,
                created_at: row.get(3)?,
                updated_at: row.get(4)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
        
        Ok(notes)
    }

    pub fn list_note_ids(&self) -> Result<Vec<Uuid>> {
        let mut stmt = self.conn.prepare(
            "SELECT id FROM notes ORDER BY updated_at DESC, created_at DESC",
        )?;

        let note_ids = stmt
            .query_map([], |row| {
                Ok(Uuid::parse_str(&row.get::<_, String>(0)?).unwrap())
            })?
            .collect::<rusqlite::Result<Vec<_>>>()?;

        Ok(note_ids)
    }

    pub fn list_notes_metadata(&self) -> Result<Vec<notes_contract::NoteMetadata>> {
        let mut stmt = self.conn.prepare(
            "SELECT id, title, created_at, updated_at FROM notes ORDER BY updated_at DESC, created_at DESC"
        )?;
        
        let metadata = stmt.query_map([], |row| {
            Ok(notes_contract::NoteMetadata {
                id: Uuid::parse_str(&row.get::<_, String>(0)?).unwrap(),
                title: row.get(1)?,
                created_at: row.get(2)?,
                updated_at: row.get(3)?,
            })
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
        
        Ok(metadata)
    }

    pub fn get_note(&self, id: Uuid) -> Result<Option<Note>> {
        let mut stmt = self.conn.prepare(
            "
            SELECT n.id, n.title, c.body, n.created_at, n.updated_at
            FROM notes n
            INNER JOIN note_contents c ON c.note_id = n.id
            WHERE n.id = ?
            "
        )?;
        
        let note = stmt.query_row(params![id.to_string()], |row| {
            Ok(Note {
                id: Uuid::parse_str(&row.get::<_, String>(0)?).unwrap(),
                title: row.get(1)?,
                body: row.get(2)?,
                created_at: row.get(3)?,
                updated_at: row.get(4)?,
            })
        }).optional()?;
        
        Ok(note)
    }

    pub fn create_note(&self, note: Note) -> Result<()> {
        self.conn.execute(
            "INSERT INTO notes (id, title, created_at, updated_at) VALUES (?, ?, ?, ?)",
            params![note.id.to_string(), note.title, note.created_at, note.updated_at],
        )?;

        self.conn.execute(
            "INSERT INTO note_contents (note_id, body) VALUES (?, ?)",
            params![note.id.to_string(), note.body],
        )?;
        
        // Store as version 1
        self.conn.execute(
            "INSERT INTO note_versions (note_id, title, body, version_number, created_at) VALUES (?, ?, ?, ?, ?)",
            params![note.id.to_string(), note.title, note.body, 1, note.created_at],
        )?;
        
        Ok(())
    }

    pub fn update_note(&self, id: Uuid, note: Note) -> Result<()> {
        // Get current version to increment
        let current_version: i32 = self.conn.query_row(
            "SELECT COALESCE(MAX(version_number), 0) FROM note_versions WHERE note_id = ?",
            params![id.to_string()],
            |row| row.get(0),
        )?;

        // Update main note
        self.conn.execute(
            "UPDATE notes SET title = ?, updated_at = ? WHERE id = ?",
            params![note.title, note.updated_at, id.to_string()],
        )?;

        self.conn.execute(
            "UPDATE note_contents SET body = ? WHERE note_id = ?",
            params![note.body, id.to_string()],
        )?;

        // Store new version
        self.conn.execute(
            "INSERT INTO note_versions (note_id, title, body, version_number, created_at) VALUES (?, ?, ?, ?, ?)",
            params![id.to_string(), note.title, note.body, current_version + 1, note.updated_at],
        )?;

        Ok(())
    }

    pub fn delete_note(&self, id: Uuid) -> Result<()> {
        self.conn.execute(
            "DELETE FROM notes WHERE id = ?",
            params![id.to_string()],
        )?;
        
        Ok(())
    }

    pub fn get_note_history(&self, id: Uuid) -> Result<Vec<(i32, Note)>> {
        let mut stmt = self.conn.prepare(
            "SELECT version_number, title, body, created_at FROM note_versions WHERE note_id = ? ORDER BY version_number DESC"
        )?;

        let versions = stmt.query_map(params![id.to_string()], |row| {
            Ok((
                row.get::<_, i32>(0)?,
                Note {
                    id,
                    title: row.get(1)?,
                    body: row.get(2)?,
                    created_at: row.get::<_, i64>(3)?,
                    updated_at: row.get::<_, i64>(3)?,
                },
            ))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;

        Ok(versions)
    }
}
