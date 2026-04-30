use std::net::SocketAddr;

use anyhow::Context;
use notes_backend::{api::{router, AppState}, db::Database, store::NotesStore};
use tokio::net::TcpListener;
use std::path::Path;
use tower_http::trace::{TraceLayer, DefaultMakeSpan, DefaultOnRequest, DefaultOnResponse, DefaultOnFailure};
use tracing_appender::non_blocking::WorkerGuard;
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt, EnvFilter};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let env_filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new("notes_backend=info,tower_http=info"));

    // stdout formatter (always enabled)
    let stdout_layer = tracing_subscriber::fmt::layer();

    // Optionally enable file logging when LOG_FILE is set. Keep the guard alive for the program
    // lifetime so the non-blocking writer flushes on drop.
    let mut file_guard: Option<WorkerGuard> = None;
    let subscriber = tracing_subscriber::registry()
    .with(env_filter)
    .with(stdout_layer);

    let file_layer = std::env::var("LOG_FILE").ok()
    .filter(|path| !path.is_empty())
    .map(|path| {
        let p = Path::new(&path);
        if let Some(parent) = p.parent() {
            if !parent.exists() {
                if let Err(e) = std::fs::create_dir_all(parent) {
                    eprintln!("failed to create log directory {}: {}", parent.display(), e);
                }
            }
        }
        let dir = p.parent().and_then(|d| d.to_str()).unwrap_or(".");
        let file_name = p.file_name().and_then(|n| n.to_str()).unwrap_or("notes.log");
        let file_appender = tracing_appender::rolling::never(dir, file_name);
        let (non_blocking, guard) = tracing_appender::non_blocking(file_appender);
        file_guard = Some(guard);
        tracing_subscriber::fmt::layer().with_writer(non_blocking)
    });
    subscriber.with(file_layer).init();



    let bind_addr = std::env::var("BIND_ADDR").unwrap_or_else(|_| "127.0.0.1:8080".to_string());
    let bind_addr: SocketAddr = bind_addr
        .parse()
        .with_context(|| format!("invalid BIND_ADDR value: {bind_addr}"))?;

    let db_path = std::env::var("DB_PATH").unwrap_or_else(|_| "notes.db".to_string());
    let db = Database::new(&db_path)
        .with_context(|| format!("failed to initialize database at {db_path}"))?;
    
    let app_state = AppState::new(NotesStore::new(db));
    let trace_layer = TraceLayer::new_for_http()
        .make_span_with(DefaultMakeSpan::new().level(tracing::Level::INFO))
        .on_request(DefaultOnRequest::new().level(tracing::Level::INFO))
        .on_response(DefaultOnResponse::new().level(tracing::Level::INFO))
        .on_failure(DefaultOnFailure::new().level(tracing::Level::ERROR));

    let app = router(app_state).layer(trace_layer);
    let listener = TcpListener::bind(bind_addr).await?;

    tracing::info!(%bind_addr, db_path, "Notes backend listening");
    axum::serve(listener, app).await?;

    Ok(())
}
