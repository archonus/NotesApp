use std::net::SocketAddr;

use anyhow::Context;
use notes_backend::{api::{router, AppState}, db::Database, store::NotesStore};
use tokio::net::TcpListener;
use tower_http::trace::TraceLayer;
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt, EnvFilter};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::registry()
        .with(EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("notes_backend=info,tower_http=info")))
        .with(tracing_subscriber::fmt::layer())
        .init();

    let bind_addr = std::env::var("BIND_ADDR").unwrap_or_else(|_| "127.0.0.1:8080".to_string());
    let bind_addr: SocketAddr = bind_addr
        .parse()
        .with_context(|| format!("invalid BIND_ADDR value: {bind_addr}"))?;

    let db_path = std::env::var("DB_PATH").unwrap_or_else(|_| "notes.db".to_string());
    let db = Database::new(&db_path)
        .with_context(|| format!("failed to initialize database at {db_path}"))?;
    
    let app_state = AppState::new(NotesStore::new(db));
    let app = router(app_state).layer(TraceLayer::new_for_http());
    let listener = TcpListener::bind(bind_addr).await?;

    tracing::info!(%bind_addr, db_path, "notes backend listening");
    axum::serve(listener, app).await?;

    Ok(())
}
