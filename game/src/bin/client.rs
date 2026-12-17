use bevy::prelude::*;
use bevy::tasks::Task;

#[derive(Resource)]
struct ConnectTokenRequestTask {
    auth_backend_addr: SocketAddr,
    task: Option<Task<ConnectToken>>,
}

// TODO: Handle rest of the client side connection flow, then I'll think about the server

/// If we have an io task that is waiting for a `ConnectToken`, we poll the task until completion,
/// then we retrieve the token and update the ClientConfig.
fn fetch_connect_token(
    mut connect_token_request: ResMut<ConnectTokenRequestTask>,
    client: Single<Entity, With<Client>>,
    mut commands: Commands,
) -> Result {
    if let Some(task) = &mut connect_token_request.task {
        if let Some(connect_token) = block_on(future::poll_once(task)) {
            info!("Received ConnectToken, starting connection!");
            let client = client.into_inner();
            commands.entity(client).insert(NetcodeClient::new(
                Authentication::Token(connect_token),
                NetcodeConfig::default(),
            )?);
            commands.trigger(Connect { entity: client });
            connect_token_request.task = None;
        }
    }
    Ok(())
}
