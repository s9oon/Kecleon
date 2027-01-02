# Global Accelerator

Game-server nodes stay private. Global Accelerator custom routing gives players
a public front door that maps into those private nodes.

The resources live in [`cluster/global_accelerator.tf`](../cluster/global_accelerator.tf):
one custom-routing accelerator per cluster/region, a listener, and an endpoint
group for the game-server subnets. The destination port range matches Agones:
`7000–7029`.

## Allow traffic

GA denies all destinations by default. After applying `cluster/`, allow traffic
for the game-server subnets:

```sh
bash scripts/allow-global-accelerator-traffic.sh
```

The script uses Terraform outputs to find the endpoint group and subnet IDs. The
Global Accelerator control-plane API is called with `--region us-west-2` because
the service is global.

## Publish the mapping

The accelerator maps public ports to private `nodeIP:hostPort` destinations.
Publish the mapping as a ConfigMap:

```sh
bash scripts/sync-global-accelerator-mapping.sh
```

The script creates the `kecleon-global-accelerator-mapping` ConfigMap in
`default` with:

- `mapping.json.gz` — `private-ip:host-port` → accelerator public port
- `accelerator-dns` — the accelerator DNS name
- `accelerator-arn` — the accelerator ARN

The backend looks up the allocated private address in this mapping and uses the
accelerator DNS/port when minting the connect token. See the
[allocator doc](allocator.md) for the allocation flow.

The mapping is static per subnet; it does not need refreshing when Fleets
autoscale. Refresh it if subnets or listener/destination port ranges change,
then restart the backend Pods so they reload it.

The backend mounts this ConfigMap at `/etc/kecleon/global-accelerator`. If the
ConfigMap is missing, the backend Pod will not start.
