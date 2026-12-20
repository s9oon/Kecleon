use core::net::{Ipv4Addr, SocketAddr};
use core::time::Duration;

use base64::engine::general_purpose::STANDARD;
use base64::Engine;
use bevy::log::LogPlugin;
use bevy::prelude::*;
use lightyear::netcode::ConnectToken;
use lightyear::prelude::client::*;
use lightyear::prelude::*;

const TICK_HZ: f64 = 60.0;

#[derive(serde::Deserialize)]
struct JoinResponse {
    token: String,
}

#[derive(Resource)]
struct ClientToken(ConnectToken);

fn main() {
    if let Err(err) = run() {
        eprintln!("{err}");
        ::std::process::exit(1);
    }
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let backend = std::env::var("KECLEON_BACKEND_URL")
        .unwrap_or_else(|_| "http://127.0.0.1:8080".to_string());

    let join: JoinResponse = reqwest::blocking::Client::new()
        .post(format!("{}/join", backend.trim_end_matches('/')))
        .send()?
        .error_for_status()?
        .json()?;

    let bytes = STANDARD.decode(&join.token)?;
    let token = ConnectToken::try_from_bytes(&bytes)?;

    App::new()
        .add_plugins(MinimalPlugins)
        .add_plugins(LogPlugin::default())
        .add_plugins(ClientPlugins {
            tick_duration: Duration::from_secs_f64(1.0 / TICK_HZ),
        })
        .insert_resource(ClientToken(token))
        .add_systems(Startup, start_client)
        .run();

    Ok(())
}

fn start_client(mut commands: Commands, token: Res<ClientToken>) {
    let entity = commands
        .spawn((
            Name::from("Client"),
            NetcodeClient::new(
                Authentication::Token(token.0.clone()),
                NetcodeConfig::default(),
            )
            .expect("create netcode client"),
            LocalAddr(SocketAddr::new(Ipv4Addr::UNSPECIFIED.into(), 0)),
            UdpIo::default(),
        ))
        .id();

    commands.trigger(Connect { entity });
}
