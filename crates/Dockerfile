# syntax=docker/dockerfile:1

# Build context: crates/
#   docker build -f crates/Dockerfile -t registry/kecleon-token-mint:latest crates

FROM rust:1-trixie AS chef
RUN cargo install cargo-chef --locked
WORKDIR /app

FROM chef AS planner
COPY . .
RUN cargo chef prepare --recipe-path recipe.json

FROM chef AS builder
COPY --from=planner /app/recipe.json recipe.json
RUN cargo chef cook --release --recipe-path recipe.json
COPY . .
RUN cargo build --release --bin token-mint

FROM debian:trixie-slim AS runtime
COPY --from=builder /app/target/release/token-mint /usr/local/bin/token-mint
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/token-mint"]
