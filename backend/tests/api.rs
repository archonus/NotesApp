use axum::{body::Body, http::{Request, StatusCode}};
use http_body_util::BodyExt;
use notes_backend::{api::{router, AppState}, store::NotesStore};
use serde_json::json;
use tower::ServiceExt;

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
