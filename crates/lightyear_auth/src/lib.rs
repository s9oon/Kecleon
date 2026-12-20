//! Mint netcode `ConnectToken`s.
//!
//! The private key lives only on trusted machines: the backend (which mints the
//! tokens) and the game servers (which validate them). Clients never see it.

use core::net::SocketAddr;

use lightyear_netcode::{ConnectToken, Key, CONNECT_TOKEN_BYTES};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("failed to generate the connect token: {0}")]
    Generate(#[from] lightyear_netcode::Error),
    #[error("failed to serialize the connect token: {0}")]
    Serialize(String),
}

/// Mints `ConnectToken`s for one project (protocol id + private key).
#[derive(Clone, Copy, Debug)]
pub struct TokenMinter {
    protocol_id: u64,
    private_key: Key,
    expire_seconds: i32,
}

impl TokenMinter {
    /// Default expiry: 30 seconds, netcode's default.
    pub fn new(protocol_id: u64, private_key: Key) -> Self {
        Self {
            protocol_id,
            private_key,
            expire_seconds: 30,
        }
    }

    /// How long the token is valid for, in seconds. Negative disables expiry.
    pub fn with_expire_seconds(mut self, seconds: i32) -> Self {
        self.expire_seconds = seconds;
        self
    }

    /// A token letting `client_id` connect to `server_addr`.
    pub fn mint(&self, server_addr: SocketAddr, client_id: u64) -> Result<ConnectToken, Error> {
        ConnectToken::build(server_addr, self.protocol_id, client_id, self.private_key)
            .expire_seconds(self.expire_seconds)
            .generate()
            .map_err(Error::Generate)
    }

    /// The same token, serialized to the bytes a client expects.
    pub fn mint_bytes(
        &self,
        server_addr: SocketAddr,
        client_id: u64,
    ) -> Result<[u8; CONNECT_TOKEN_BYTES], Error> {
        self.mint(server_addr, client_id)?
            .try_into_bytes()
            .map_err(|error| Error::Serialize(error.to_string()))
    }
}

/// Decode a token from its wire bytes.
pub fn parse_token(bytes: &[u8]) -> Result<ConnectToken, lightyear_netcode::InvalidTokenError> {
    ConnectToken::try_from_bytes(bytes)
}
