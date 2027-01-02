# syntax=docker/dockerfile:1

# Build context: game/
#   docker build -t registry/kecleon-gameserver:latest game
#
# NOTE: if game/ starts path-depending on crates/* (e.g. crates/kecleon), the
# build context has to become the repo root and you must also COPY crates/.

# Pull official rust image for debian
FROM rust:1-trixie AS chef
# protoc + well-known google/protobuf/*.proto are needed by the agones crate's build.rs
RUN apt-get update \
    && apt-get install -y --no-install-recommends protobuf-compiler libprotobuf-dev \
    && rm -rf /var/lib/apt/lists/*
# Install cargo-chef for faster build time
RUN cargo install cargo-chef --locked
WORKDIR /app

# LAYER 1

# Generate the recipe.json (the file cargo-chef uses)
FROM chef AS planner
COPY Cargo.toml Cargo.lock ./
COPY src ./src
RUN cargo chef prepare --recipe-path recipe.json

# LAYER 2

# Compile dependencies
FROM chef AS builder
COPY --from=planner /app/recipe.json recipe.json
# Build dependencies - this is the caching Docker layer!
RUN cargo chef cook --release --features server --recipe-path recipe.json
# Build application
COPY Cargo.toml Cargo.lock ./
COPY src ./src
RUN cargo build --release --bin server --features server

# LAYER 3

# We do not need the Rust toolchain to run the binary!
FROM debian:trixie-slim AS runtime
WORKDIR /app
# Copy only the compiled server binary; nothing else from the builder is needed
COPY --from=builder /app/target/release/server /usr/local/bin/server
EXPOSE 5000/udp
ENTRYPOINT ["/usr/local/bin/server"]
