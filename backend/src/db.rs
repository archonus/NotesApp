use anyhow::Result;
use rusqlite::{Connection, OptionalExtension, params};
use uuid::Uuid;

use notes_contract::Note;

const NOTE_SNAPSHOT_INTERVAL: i32 = 5;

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
                version_number INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                title_diff TEXT,
                body_diff TEXT,
                FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE,
                UNIQUE (note_id, version_number)
            );

            CREATE TABLE IF NOT EXISTS note_version_snapshots (
                note_version_id INTEGER PRIMARY KEY,
                note_id TEXT NOT NULL,
                title TEXT NOT NULL,
                body TEXT NOT NULL,
                created_at INTEGER NOT NULL,
                FOREIGN KEY (note_version_id) REFERENCES note_versions(id) ON DELETE CASCADE,
                FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_note_versions_note_id 
                ON note_versions(note_id);
            CREATE INDEX IF NOT EXISTS idx_note_versions_created_at 
                ON note_versions(created_at);
            CREATE INDEX IF NOT EXISTS idx_note_version_snapshots_note_id_created_at
                ON note_version_snapshots(note_id, created_at);
            ",
        )?;

        self.migrate_legacy_note_versions_schema()?;
        Ok(())
    }

    fn column_exists(&self, table: &str, column: &str) -> Result<bool> {
        let mut stmt = self
            .conn
            .prepare(&format!("PRAGMA table_info({})", table))?;
        let mut rows = stmt.query([])?;

        while let Some(row) = rows.next()? {
            let existing_name: String = row.get(1)?;
            if existing_name == column {
                return Ok(true);
            }
        }

        Ok(false)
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

    pub fn get_snapshot_at_or_before(&self, id: Uuid, timestamp: i64) -> Result<Option<Note>> {
        let mut stmt = self.conn.prepare(
            "
            SELECT title, body, created_at
            FROM note_version_snapshots
            WHERE note_id = ? AND created_at <= ?
            ORDER BY created_at DESC, note_version_id DESC
            LIMIT 1
            ",
        )?;

        let note = stmt
            .query_row(params![id.to_string(), timestamp], |row| {
                let version_created_at = row.get::<_, i64>(2)?;
                Ok(Note {
                    id,
                    title: row.get(0)?,
                    body: row.get(1)?,
                    created_at: version_created_at,
                    updated_at: version_created_at,
                })
            })
            .optional()?;

        Ok(note)
    }

    pub fn reconstruct_note_version(&self, id: Uuid, version_number: i32) -> Result<Option<Note>> {
        let Some((snapshot_version, mut note)) = self.get_closest_snapshot_version(id, version_number)? else {
            return Ok(None);
        };

        if snapshot_version == version_number {
            return Ok(Some(note));
        }

        let mut stmt = self.conn.prepare(
            "
            SELECT version_number, title_diff, body_diff
            FROM note_versions
            WHERE note_id = ? AND version_number > ? AND version_number <= ?
            ORDER BY version_number ASC
            ",
        )?;

        let mut rows = stmt.query(params![id.to_string(), snapshot_version, version_number])?;
        while let Some(row) = rows.next()? {
            let _version_number: i32 = row.get(0)?;
            let title_diff: Option<String> = row.get(1)?;
            let body_diff: Option<String> = row.get(2)?;

            if let Some(diff) = title_diff {
                note.title = apply_patch(&note.title, &diff)?;
            }
            if let Some(diff) = body_diff {
                note.body = apply_patch(&note.body, &diff)?;
            }
        }

        Ok(Some(note))
    }

    fn get_closest_snapshot_version(
        &self,
        id: Uuid,
        version_number: i32,
    ) -> Result<Option<(i32, Note)>> {
        let mut stmt = self.conn.prepare(
            "
            SELECT v.version_number, s.title, s.body, s.created_at
            FROM note_versions v
            INNER JOIN note_version_snapshots s ON s.note_version_id = v.id
            WHERE v.note_id = ? AND v.version_number <= ?
            ORDER BY v.version_number DESC
            LIMIT 1
            ",
        )?;

        let snapshot = stmt
            .query_row(params![id.to_string(), version_number], |row| {
                let version = row.get::<_, i32>(0)?;
                let timestamp = row.get::<_, i64>(3)?;
                Ok((
                    version,
                    Note {
                        id,
                        title: row.get(1)?,
                        body: row.get(2)?,
                        created_at: timestamp,
                        updated_at: timestamp,
                    },
                ))
            })
            .optional()?;

        Ok(snapshot)
    }

    pub fn get_version_number_at_or_before(&self, id: Uuid, timestamp: i64) -> Result<Option<i32>> {
        let mut stmt = self.conn.prepare(
            "SELECT version_number FROM note_versions WHERE note_id = ? AND created_at <= ? ORDER BY version_number DESC LIMIT 1",
        )?;

        let version = stmt
            .query_row(params![id.to_string(), timestamp], |row| row.get::<_, i32>(0))
            .optional()?;

        Ok(version)
    }

    pub fn create_note(&self, note: &Note) -> Result<i64> {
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
            "INSERT INTO note_versions (note_id, version_number, created_at, title_diff, body_diff) VALUES (?, ?, ?, ?, ?)",
            params![note.id.to_string(), 1, note.created_at, Option::<String>::None, Option::<String>::None],
        )?;

        Ok(self.conn.last_insert_rowid())
    }

    pub fn insert_note_version_snapshot(&self, note_version_id: i64, note: &Note) -> Result<()> {
        self.conn.execute(
            "INSERT INTO note_version_snapshots (note_version_id, note_id, title, body, created_at) VALUES (?, ?, ?, ?, ?)",
            params![note_version_id, note.id.to_string(), note.title, note.body, note.updated_at],
        )?;

        Ok(())
    }

    pub fn update_note(
        &self,
        id: Uuid,
        note: &Note,
        title_diff: Option<String>,
        body_diff: Option<String>,
    ) -> Result<i64> {
        self.conn.execute_batch("BEGIN IMMEDIATE TRANSACTION;")?;

        let result = (|| -> Result<i64> {
            let current_version: i32 = self.conn.query_row(
                "SELECT COALESCE(MAX(version_number), 0) FROM note_versions WHERE note_id = ?",
                params![id.to_string()],
                |row| row.get(0),
            )?;

            let next_version = current_version + 1;

            self.conn.execute(
                "UPDATE notes SET title = ?, updated_at = ? WHERE id = ?",
                params![note.title, note.updated_at, id.to_string()],
            )?;

            self.conn.execute(
                "UPDATE note_contents SET body = ? WHERE note_id = ?",
                params![note.body, id.to_string()],
            )?;

            self.conn.execute(
                "INSERT INTO note_versions (note_id, version_number, created_at, title_diff, body_diff) VALUES (?, ?, ?, ?, ?)",
                params![id.to_string(), next_version, note.updated_at, title_diff, body_diff],
            )?;

            let version_id = self.conn.last_insert_rowid();

            if should_store_snapshot(next_version) {
                self.insert_note_version_snapshot(version_id, note)?;
            }

            Ok(version_id)
        })();

        match result {
            Ok(version_id) => {
                self.conn.execute_batch("COMMIT;")?;
                Ok(version_id)
            }
            Err(error) => {
                let _ = self.conn.execute_batch("ROLLBACK;");
                Err(error)
            }
        }
    }

    pub fn delete_note(&self, id: Uuid) -> Result<()> {
        self.conn.execute(
            "DELETE FROM notes WHERE id = ?",
            params![id.to_string()],
        )?;
        
        Ok(())
    }

    fn migrate_legacy_note_versions_schema(&self) -> Result<()> {
        let has_legacy_title = self.column_exists("note_versions", "title")?;
        let has_legacy_body = self.column_exists("note_versions", "body")?;

        if !(has_legacy_title || has_legacy_body) {
            return Ok(());
        }

        let has_title_diff = self.column_exists("note_versions", "title_diff")?;
        let has_body_diff = self.column_exists("note_versions", "body_diff")?;

        self.conn.execute_batch(
            "
            BEGIN;

            CREATE TABLE note_versions_new (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                note_id TEXT NOT NULL,
                version_number INTEGER NOT NULL,
                created_at INTEGER NOT NULL,
                title_diff TEXT,
                body_diff TEXT,
                FOREIGN KEY (note_id) REFERENCES notes(id) ON DELETE CASCADE,
                UNIQUE (note_id, version_number)
            );
            ",
        )?;

        let migrate_versions_sql = match (has_title_diff, has_body_diff) {
            (true, true) => {
                "INSERT INTO note_versions_new (note_id, version_number, created_at, title_diff, body_diff)
                 SELECT note_id, version_number, created_at, title_diff, body_diff FROM note_versions"
            }
            (true, false) => {
                "INSERT INTO note_versions_new (note_id, version_number, created_at, title_diff, body_diff)
                 SELECT note_id, version_number, created_at, title_diff, NULL FROM note_versions"
            }
            (false, true) => {
                "INSERT INTO note_versions_new (note_id, version_number, created_at, title_diff, body_diff)
                 SELECT note_id, version_number, created_at, NULL, body_diff FROM note_versions"
            }
            (false, false) => {
                "INSERT INTO note_versions_new (note_id, version_number, created_at, title_diff, body_diff)
                 SELECT note_id, version_number, created_at, NULL, NULL FROM note_versions"
            }
        };
        self.conn.execute(migrate_versions_sql, [])?;

        self.conn.execute(
            "
            INSERT INTO note_version_snapshots (note_version_id, note_id, title, body, created_at)
            SELECT nv_new.id, nv_old.note_id, nv_old.title, nv_old.body, nv_old.created_at
            FROM note_versions nv_old
            INNER JOIN note_versions_new nv_new
                ON nv_new.note_id = nv_old.note_id
               AND nv_new.version_number = nv_old.version_number
            ",
            [],
        )?;

        self.conn.execute_batch(
            "
            DROP TABLE note_versions;
            ALTER TABLE note_versions_new RENAME TO note_versions;

            CREATE INDEX IF NOT EXISTS idx_note_versions_note_id
                ON note_versions(note_id);
            CREATE INDEX IF NOT EXISTS idx_note_versions_created_at
                ON note_versions(created_at);

            COMMIT;
            ",
        )?;

        Ok(())
    }

    

}

fn apply_patch(value: &str, patch_text: &str) -> Result<String> {
    let patch = diffy::Patch::from_str(patch_text)
        .map_err(|err| anyhow::anyhow!("failed to parse patch: {err}"))?;
    diffy::apply(value, &patch)
        .map_err(|err| anyhow::anyhow!("failed to apply patch: {err}"))
}

fn should_store_snapshot(version_number: i32) -> bool {
    version_number % NOTE_SNAPSHOT_INTERVAL == 0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reconstructs_exact_version_from_sparse_snapshots() {
        let db = Database::new(":memory:").expect("create db");
        let note_id = Uuid::new_v4();

        let created = Note {
            id: note_id,
            title: "Title v1".into(),
            body: "alpha\nbeta".into(),
            created_at: 1,
            updated_at: 1,
        };
        let version_1 = db.create_note(&created).expect("create note");
        db.insert_note_version_snapshot(version_1, &created)
            .expect("insert initial snapshot");

        let updated_2 = Note {
            id: note_id,
            title: "Title v2".into(),
            body: "alpha-server\nbeta".into(),
            created_at: 1,
            updated_at: 2,
        };
        let version_2 = db
            .update_note(
                note_id,
                &updated_2,
                Some(diffy::create_patch(&created.title, &updated_2.title).to_string()),
                Some(diffy::create_patch(&created.body, &updated_2.body).to_string()),
            )
            .expect("insert version 2");

        let updated_3 = Note {
            id: note_id,
            title: "Title v3".into(),
            body: "alpha-server\nbeta-client".into(),
            created_at: 1,
            updated_at: 3,
        };
        let _version_3 = db
            .update_note(
                note_id,
                &updated_3,
                Some(diffy::create_patch(&updated_2.title, &updated_3.title).to_string()),
                Some(diffy::create_patch(&updated_2.body, &updated_3.body).to_string()),
            )
            .expect("insert version 3");

        let reconstructed = db
            .reconstruct_note_version(note_id, 3)
            .expect("reconstruct version 3")
            .expect("version exists");

        assert_eq!(reconstructed.title, updated_3.title);
        assert_eq!(reconstructed.body, updated_3.body);
        assert_eq!(version_2, 2);
    }

    #[test]
    fn stores_periodic_snapshots_on_update() {
        let db = Database::new(":memory:").expect("create db");
        let note_id = Uuid::new_v4();

        let mut note = Note {
            id: note_id,
            title: "Title v1".into(),
            body: "body v1".into(),
            created_at: 1,
            updated_at: 1,
        };

        let version_1 = db.create_note(&note).expect("create note");
        db.insert_note_version_snapshot(version_1, &note)
            .expect("insert initial snapshot");

        for version in 2..=5 {
            let next_note = Note {
                id: note_id,
                title: format!("Title v{version}"),
                body: format!("body v{version}"),
                created_at: 1,
                updated_at: version as i64,
            };

            db.update_note(
                note_id,
                &next_note,
                Some(diffy::create_patch(&note.title, &next_note.title).to_string()),
                Some(diffy::create_patch(&note.body, &next_note.body).to_string()),
            )
            .expect("update note");

            note = next_note;
        }

        let snapshot_count: i64 = db
            .conn
            .query_row(
                "SELECT COUNT(*) FROM note_version_snapshots WHERE note_id = ?",
                params![note_id.to_string()],
                |row| row.get(0),
            )
            .expect("count snapshots");

        assert_eq!(snapshot_count, 2);
    }
}
