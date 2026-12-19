# WATERLINE networking

Run the headless host with Godot 4.7.2:

```sh
godot --headless --path . --script res://src/net/server_main.gd
```

Pass `-- --port=7000 --bind=127.0.0.1 --room=room.shaft_nine` to override server options. The room defaults to the lowest available room tier in the registry. Use a single host process per town save. It admits one active pair at a time, so the next pair inherits the committed town rather than racing another writer with a stale snapshot. While they wait, clients can cancel at any time. The existing greybox still uses `Session.Loopback`; it is not the remote client.

A player-facing scene can instantiate `enet_client.gd`, call `connect_to_host(address, port)`, poll it each frame, and use `status_changed`, `view_changed` and `command_reply`. `find_partner`, `cancel_search`, `submit`, `leave_crossing` and `close` go through that client. Render `view()` only while the state is `crossing`. Status and receipts are reliable; whole views use an ordered, replaceable stream. The server runs `tick_hz` simulation steps per second and sends `snapshot_hz` views per second, including repeats when the simulation has not stepped. The clocks are separate. The client drops frames for other crossings and clears the old view when its crossing ends.

The optional `surface_cell_for_draw(duration_seconds)` animates between the last two confirmed adjacent cells for drawing only. It never changes the projection, movement rules, or passability. Use only the newest confirmed surface view to decide if a cell is passable; the renderer cannot infer the brake or the under player's actions. No remote scene is wired to the animation yet.

## Separation

The server gets the sender from ENet, assigns that connection one seat, and stamps the actor before handing an intent to the sim. It never reads a peer or layer selector from a packet. Connection admission and session ID must both match. Each outgoing view calls exactly one role's `Projection` function and is sent to one ENet peer. Replies contain only an acceptance bit. A remote client has no state, registry or simulator reference, no combined snapshot, and no route to ask for another seat's view. Tests inspect raw received datagrams so a client-side filter cannot mask a routing error. Projection content remains owned and tested by the projection module.

This build defaults to loopback. ENet by itself does not encrypt traffic or authenticate a player account; use a trusted network for remote play. Do not expose this prototype directly to the public internet. It pairs different connections, not verified human identities. Persistent profiles remain local to the greybox until the server has authenticated per-player identity and profile ownership.

## Bounded frames

A frame carries current state only. Its collections are bounded by the room and economy definitions, not by how long this or previous pairs played. Both roles omit the event log. Surface carries at most one current marker for its canonical lantern location. Local diagnostics, ending records and the saved town retain their history. If a later UI needs a separate event stream, filter it by role on the server before encoding anything.

For repeated sends the transport reuses already encoded bytes for that recipient. A sim step, an intent dispatched to the sim, or a crossing change invalidates the bytes. The cache never selects a role or changes the snapshot schedule.

## If the partner disappears

Queue wait and idle use a monotonic clock, independent of the simulation and snapshot rates. The queue applies `pairing.min_wait_seconds` to both seats.

A transport disconnect, explicit leave, or lack of accepted gameplay input for `pairing.idle_timeout_seconds` ends both seats. Sending lobby packets, rejected actions or transport keepalives does not count as gameplay. No one inherits the abandoned partner's abilities, world state or pending moves. Already committed town changes persist, and rematching creates a fresh crossing. A lost network link is detected by the transport, not guessed from a single missed packet.

When `state` is `ended`, the scene can say: "This crossing has ended. Repairs already made stay in the town." The actions are **Find a new partner** and **Leave**. `join` is explicit, not automatic, and a player can close the client whether waiting, crossing or at the end card. On the disconnected client, `lost` instead offers reconnect and exit. The current greybox does not render these cards.

Run `bash tools/ci.sh` for the lane suites and the rest of the game. For host, client, and
admission changes, also run `bash tools/net_process_smoke.sh` as described in the
[networking skill](../../skills/godot-multiplayer/SKILL.md). It uses a separate host process and
a disposable town store; it does not replace the raw packet coverage in the lane suite.
