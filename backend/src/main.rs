use std::net::SocketAddr;

use anyhow::Context;
use notes_backend::{api::{router, AppState}, store::NotesStore};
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

    let app_state = AppState::new(NotesStore::default());
    let app = router(app_state).layer(TraceLayer::new_for_http());
    let listener = TcpListener::bind(bind_addr).await?;

    tracing::info!(%bind_addr, "notes backend listening");
    axum::serve(listener, app).await?;

    Ok(())
}
