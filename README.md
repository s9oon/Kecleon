# Kecleon

Kecleon hosts dedicated game servers on Kubernetes using Agones.

For infrastructure and deployment, see [terraform/README.md](terraform/README.md)
and [deploy.md](terraform/docs/deploy.md).

## Agones objects

Kubernetes understands Pods, but it doesn't understand game sessions. Agones adds
custom resources on top of Kubernetes:

- **Fleet** — keeps a desired number of warm game servers. This is the resource
  you normally write.
- **GameServerSet** — created by the Fleet to manage the GameServers.
- **GameServer** — one game server instance. Agones creates a Pod for it.
- **Pod** — the container that actually runs the game server.

```
Fleet
└── GameServerSet
    └── GameServer
        └── Pod
```

## Lifecycle

1. A Fleet declares `replicas`. Agones creates that many GameServers and their
   Pods ahead of time.
2. The game server container starts and calls `sdk.ready()`.
   - **Ready** means the process is alive and willing to accept a match.
   - Until it calls `sdk.ready()`, the allocator will not choose it.
   - If health checks are enabled, it must also call `sdk.health()`
     periodically, or Agones marks it Unhealthy.
3. A Ready server is running, but it is not reserved for anyone yet.
4. Your backend asks the **allocator service** to allocate a server. The
   allocator picks a Ready GameServer, marks it **Allocated**, and returns its
   address and ports.
   - Allocation is a reservation, not a server start. The Pod is already running.
   - If there are no Ready servers, allocation fails. The Fleet's replicas are
     the pool of available servers.
5. The backend gives the client the returned address and port. The client
   connects to the game server.
6. When the session is over, the game server calls `sdk.shutdown()`. Agones
   stops the Pod and the Fleet creates a replacement. A server can also call
   `sdk.ready()` again to return to the pool for reuse.

## The allocation result

A successful allocation returns something like:

```json
{
  "gameServerName": "kecleon-abcde",
  "ports": [{ "name": "game", "port": 7463 }],
  "address": "1.2.3.4",
  "nodeName": "ip-10-0-1-23"
}
```

The client connects to `address` + `port`, for example `1.2.3.4:7463`. If there
are multiple ports, choose the right one by `name`. The returned port is the
dynamic host port Agones assigned, not the `containerPort` inside the Pod.
`gameServerName` and `nodeName` are for tracking and debugging, not for the
connection.

## The two steps that matter

- `sdk.ready()` is the **game server** saying "I am running and ready to take a
  match."
- Allocation is the **backend** saying "reserve this particular server for this
  match."

A Ready server can be allocated by anyone; an Allocated server is reserved for
the session that claimed it. That separation is why a server is Ready first and
Allocated second.

The allocator is a separate service that runs in the cluster. It uses mTLS: the
backend presents a client certificate and verifies the allocator's server
certificate. That is why the allocator has its own TLS certificate setup. The
game server itself normally does not talk to the allocator; the backend or
matchmaker does.
