use axum::{body::Body, http::{Request, StatusCode}};
use http_body_util::BodyExt;
use notes_backend::{api::{router, AppState}, store::NotesStore};
use serde_json::json;
use tower::ServiceExt;
use uuid::Uuid;

#[tokio::test]
async fn healthz_reports_live_database() {
    let app = router(AppState::new(NotesStore::default()));

    let response = app
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/healthz")
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");

    assert_eq!(response.status(), StatusCode::OK);

    let bytes = response
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();

    let payload: serde_json::Value = serde_json::from_slice(&bytes).expect("healthz payload");
    assert_eq!(payload["status"], "ok");
    assert_eq!(payload["database"]["live"], true);
}

#[tokio::test]
async fn creates_and_lists_notes_through_http() {
    let app = router(AppState::new(NotesStore::default()));

    let create_response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/notes")
                .header("content-type", "application/json")
                .body(Body::from(json!({"title": "Launch", "body": "Ship the notes app"}).to_string()))
                .expect("request"),
        )
        .await
        .expect("response");

    assert_eq!(create_response.status(), StatusCode::CREATED);

    let list_response = app
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/notes")
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");

    assert_eq!(list_response.status(), StatusCode::OK);

    let bytes = list_response
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();

    let notes: Vec<notes_contract::Note> = serde_json::from_slice(&bytes).expect("notes payload");
    assert_eq!(notes.len(), 1);
    assert_eq!(notes[0].title, "Launch");
}

#[tokio::test]
async fn lists_note_ids_through_http() {
    let app = router(AppState::new(NotesStore::default()));

    let create_one = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/notes")
                .header("content-type", "application/json")
                .body(Body::from(json!({"title": "One", "body": "First"}).to_string()))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(create_one.status(), StatusCode::CREATED);
    let bytes = create_one
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();
    let first_note: notes_contract::Note = serde_json::from_slice(&bytes).expect("note payload");

    let create_two = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/notes")
                .header("content-type", "application/json")
                .body(Body::from(json!({"title": "Two", "body": "Second"}).to_string()))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(create_two.status(), StatusCode::CREATED);
    let bytes = create_two
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();
    let second_note: notes_contract::Note = serde_json::from_slice(&bytes).expect("note payload");

    let ids_response = app
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/notes/ids")
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");

    assert_eq!(ids_response.status(), StatusCode::OK);

    let bytes = ids_response
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();

    let ids: Vec<Uuid> = serde_json::from_slice(&bytes).expect("ids payload");
    assert_eq!(ids.len(), 2);
    assert!(ids.contains(&first_note.id));
    assert!(ids.contains(&second_note.id));
}

#[tokio::test]
async fn gets_specific_note_version_through_http() {
    let app = router(AppState::new(NotesStore::default()));

    let create_response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/notes")
                .header("content-type", "application/json")
                .body(Body::from(json!({"title": "One", "body": "First"}).to_string()))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(create_response.status(), StatusCode::CREATED);

    let bytes = create_response
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();
    let created: notes_contract::Note = serde_json::from_slice(&bytes).expect("note payload");

    let update_response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PUT")
                .uri(format!("/api/notes/{}", created.id))
                .header("content-type", "application/json")
                .body(Body::from(json!({"title": "Two", "body": "Second"}).to_string()))
                .expect("request"),
        )
        .await
        .expect("response");
    assert_eq!(update_response.status(), StatusCode::OK);

    let version_response = app
        .oneshot(
            Request::builder()
                .method("GET")
                .uri(format!("/api/notes/{}/versions/1", created.id))
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("response");

    assert_eq!(version_response.status(), StatusCode::OK);

    let bytes = version_response
        .into_body()
        .collect()
        .await
        .expect("body")
        .to_bytes();

    let version: notes_contract::Note = serde_json::from_slice(&bytes).expect("version payload");
    assert_eq!(version.title, "One");
    assert_eq!(version.body, "First");
}
