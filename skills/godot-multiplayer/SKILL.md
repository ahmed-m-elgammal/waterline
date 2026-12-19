---
name: godot-multiplayer
description: Runs a separate headless host and client probe for WATERLINE networking. Use for server startup, matchmaking, session transitions or packet routing. Not for automatic scene replication.
---

# Test the host outside the client process

**Adapted:** Keep the upstream two-process smoke test and authority checks. Use WATERLINE's pinned Godot 4.7.2, real `server_main.gd` and `enet_client.gd`. Do not import 4.8 example code, replicate the scene tree, or synchronize authoritative state to clients.

1. On the Linux development/CI target, run `GODOT=/path/to/godot bash tools/net_process_smoke.sh`. The host binds an ephemeral loopback port and uses a disposable save directory. A second Godot process drives the two production client endpoints; it must reach lobby, observe a lone waiter, pair into opposite isolated views, end a crossing, and see both stale views cleared. Neither the developer's save nor an external host is part of the test.
2. Run `bash tools/ci.sh` too. The existing network suite tests actual received packets and projection lint, which a production client's filter can mask. Keep both checks: a boot/pair smoke is not proof of what never went on the wire, and an in-process UDP test is not proof that the shipped headless entry point boots.
3. For any changed transition, add a bounded assertion at the boundary: no role state while waiting or ended, no automatic rejoin, new session on explicit rematch, safe single-role view only after admission. Test that repairs already committed survive a fresh pairing; do not resume the abandoned session. Never send another role's state or preview the one final reveal.

The current greybox uses `Session.Loopback`; passing this skill does not test a rendered remote client. Keep smoke tests local. The prototype is not configured for public internet exposure.
