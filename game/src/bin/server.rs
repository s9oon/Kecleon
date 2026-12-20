use core::net::{Ipv4Addr, SocketAddr};
use core::time::Duration;
use std::collections::HashSet;
use std::sync::{Arc, RwLock};

use bevy::log::LogPlugin;
use bevy::prelude::*;
use lightyear::netcode::server_plugin::{NetcodeConfig, NetcodeServer};
use lightyear::prelude::server::*;
use lightyear::prelude::*;

const TICK_HZ: f64 = 60.0;
const PORT: u16 = 5000;

#[tokio::main(flavor = "multi_thread", worker_threads = 4)]
async fn main() {
    ::std::process::exit(match run().await {
        Ok(_) => {
            println!("Rust Game Server finished.");
            0
        }
        Err(msg) => {
            println!("{}", msg);
            1
        }
    });
}

async fn run() -> Result<(), String> {
    let mut sdk = agones::Sdk::new(None, None)
        .await
        .map_err(|e| format!("unable to create sdk client: {e}"))?;

    println!("Marking server as ready...");
    sdk.ready()
        .await
        .map_err(|e| format!("Could not run Ready(): {e}"))?;
    println!("...marked Ready");

    App::new()
        .add_plugins(MinimalPlugins)
        .add_plugins(LogPlugin::default())
        .add_plugins(ServerPlugins {
            tick_duration: Duration::from_secs_f64(1.0 / TICK_HZ),
        })
        .init_resource::<ClientIds>()
        .add_systems(Startup, start_server)
        .add_observer(handle_connect_event)
        .run();

    Ok(())
}

fn start_server(mut commands: Commands) {
    let protocol_id: u64 = std::env::var("KECLEON_PROTOCOL_ID")
        .expect("KECLEON_PROTOCOL_ID must be set")
        .parse()
        .expect("KECLEON_PROTOCOL_ID must be a u64");

    let private_key = read_private_key();

    let entity = commands
        .spawn((
            Name::from("Server"),
            NetcodeServer::new(NetcodeConfig {
                protocol_id,
                private_key,
                // Agones gives the pod a dynamic host port, so the token's
                // server address (node:hostPort) differs from LocalAddr
                // (0.0.0.0:5000). Skip the whitelist check for now.
                server_addr_check: false,
                ..Default::default()
            }),
            LocalAddr(SocketAddr::new(Ipv4Addr::UNSPECIFIED.into(), PORT)),
            ServerUdpIo,
        ))
        .id();

    commands.trigger(Start { entity });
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

#[derive(Resource, Default)]
struct ClientIds(Arc<RwLock<HashSet<u64>>>);

/// Update the list of connected client ids when a client connects
fn handle_connect_event(
    trigger: On<Add<Connected>>,
    query: Query<&RemoteId, With<ClientOf>>,
    client_ids: Res<ClientIds>,
) {
    let Ok(remote_id) = query.get(trigger.entity) else {
        return;
    };
    if let PeerId::Netcode(client_id) = remote_id.0 {
        info!("Client connected: {}. Adding to ClientIds.", client_id);
        client_ids.0.write().unwrap().insert(client_id);
    }
}
