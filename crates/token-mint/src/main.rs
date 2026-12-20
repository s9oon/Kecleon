use std::net::SocketAddr;

use axum::extract::State;
use axum::http::{header, HeaderMap, StatusCode};
use axum::routing::post;
use axum::{Json, Router};
use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use lightyear_auth::TokenMinter;
use serde::{Deserialize, Serialize};

#[derive(Clone)]
struct AppState {
    minter: TokenMinter,
    secret: String,
}

#[derive(Deserialize)]
struct MintRequest {
    server_addr: String,
    client_id: u64,
}

#[derive(Serialize)]
struct MintResponse {
    token: String,
}

#[derive(Serialize)]
struct ErrorBody {
    error: String,
}

type ApiError = (StatusCode, Json<ErrorBody>);

fn error(status: StatusCode, msg: impl Into<String>) -> ApiError {
    (
        status,
        Json(ErrorBody {
            error: msg.into(),
        }),
    )
}

#[tokio::main]
async fn main() {
    let protocol_id: u64 = std::env::var("KECLEON_PROTOCOL_ID")
        .expect("KECLEON_PROTOCOL_ID must be set")
        .parse()
        .expect("KECLEON_PROTOCOL_ID must be a u64");

    let private_key = read_private_key();
    let secret = std::env::var("KECLEON_MINT_SECRET").expect("KECLEON_MINT_SECRET must be set");

    let state = AppState {
        minter: TokenMinter::new(protocol_id, private_key),
        secret,
    };

    let app = Router::new()
        .route("/internal/mint", post(mint))
        .with_state(state);

    // listen on all interfaces, port 8080
    let listener = tokio::net::TcpListener::bind("0.0.0.0:8080").await.unwrap();
    axum::serve(listener, app).await.unwrap();
}

async fn mint(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(req): Json<MintRequest>,
) -> Result<Json<MintResponse>, ApiError> {
    let Some(auth) = headers
        .get(header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
    else {
        return Err(error(
            StatusCode::UNAUTHORIZED,
            "missing Authorization header",
        ));
    };
    let Some(provided) = auth.strip_prefix("Bearer ") else {
        return Err(error(
            StatusCode::UNAUTHORIZED,
            "expected Bearer token",
        ));
    };
    if !constant_time_eq(provided.as_bytes(), state.secret.as_bytes()) {
        return Err(error(StatusCode::UNAUTHORIZED, "invalid mint secret"));
    }

    let server_addr: SocketAddr = req.server_addr.parse().map_err(|_| {
        error(
            StatusCode::BAD_REQUEST,
            "server_addr must be an IP:port",
        )
    })?;
    if req.client_id == 0 {
        return Err(error(
            StatusCode::BAD_REQUEST,
            "client_id must be non-zero",
        ));
    }

    let token = state
        .minter
        .mint_bytes(server_addr, req.client_id)
        .map_err(|e| error(StatusCode::INTERNAL_SERVER_ERROR, e.to_string()))?;

    Ok(Json(MintResponse {
        token: STANDARD.encode(token),
    }))
}

/// `KECLEON_PRIVATE_KEY` is 32 comma-separated bytes, e.g. `1,2,3,...`.
fn read_private_key() -> [u8; 32] {
    let raw = std::env::var("KECLEON_PRIVATE_KEY").expect("KECLEON_PRIVATE_KEY must be set");
    let bytes: Vec<u8> = raw
        .split(',')
        .map(|n| n.trim().parse::<u8>().expect("key bytes must be 0..=255"))
        .collect();
    bytes
        .try_into()
        .expect("KECLEON_PRIVATE_KEY must contain exactly 32 bytes")
}

fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}
