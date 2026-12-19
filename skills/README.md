# WATERLINE skills

Open the first skill for your lane when planning a change. It names the check that should change your work, not tools to install. The [module contract](../docs/MODULE_CONTRACT.md) and validated project data still own the rules. These are project-local adaptations of the [upstream catalog](https://github.com/gamedev-skills/awesome-gamedev-agent-skills) at `47ad654288b1dfa9056d8109af64e0e337e9e4d9`, not a plug-in or an automatic router.

| Lane | Read first | What changes in the lane |
| --- | --- | --- |
| L1 World and linkage | [Level design](level-design/SKILL.md) | Prove the tick before, at, and after a crossing boundary, not only a clean script. |
| L2 Economy and tools | [Roguelike, without resets](roguelike/SKILL.md) | Compare a tool to no tool, and keep it only if it changes a real choice without adding power. |
| L3 Meta and persistence | [Save systems](save-systems/SKILL.md) | Verify the next pair gets the one durable repair without its authorship, including after reload. |
| L4 Networking | [Godot multiplayer](godot-multiplayer/SKILL.md) | Run the production host in a separate process alongside the packet-level suite. |
| L5 Room content | [Puzzle solvability](puzzle/SKILL.md) | Prove legal paired routes and recovery from a missed window on clean and inherited fixtures. |
| L6 Replayability | [Procedural gen, as a schedule sweep](procedural-gen/SKILL.md) | Sweep repeatable authored scenarios and count different decisions, not map or tick noise. |
| L6 Replayability, human sessions | [Prototype fast](prototype-fast/SKILL.md) | Watch strangers choose whether to retry, then use a scored card to make one keep, retune or cut decision. |
| All lanes | [Godot headless testing](godot-gdscript-headless-testing/SKILL.md) | Show that the expected assertions actually ran and that engine errors fail the build. |

## Deliberately unused

| Entries | Why they are not installed |
| --- | --- |
| Router | One engine and named lanes already decide where each change goes; no external auto-load instructions needed. |
| `game-loop`, `game-jam` | Borrowed the held-back replay and cut rule into `prototype-fast`; no autonomous pass budgets, project starter or jam process to run. |
| `game-docs` | The module contract, schema and lane briefs already have owners. A parallel design-doc system would duplicate them. |
| `godot-resources`, `card-game` | The reusable part, typed content and one interpreter, already exists. No second data format, card model, or deck loop. |
| `godot-gdscript`, `godot-nodes-scenes`, `godot-signals-groups` | Reference when a concrete API problem warrants it. They don't change this milestone's simulation/projection contract. |
| `godot-2d-movement`, `godot-3d-essentials`, `godot-physics`, `godot-tilemap`, `physics-tuning`, `platformer` | WATERLINE's paths are tick-based and authored; no physics movement port, new geometry stack, or platforming scope. |
| `godot-animation`, `godot-audio`, `godot-shaders`, `godot-ui-control`, `audio-design`, `camera-systems`, `create-game-assets`, `game-feel`, `game-ui-ux`, `game-visuals`, `input-systems`, `shader-programming` | Defer until a measured role cue, input or presentation problem needs one. Do not polish around a choice that doesn't work. |
| `performance-optimization` | Profile an observed bottleneck first. No speculative performance project. |
| `ai-behavior-trees-utility-ai`, `dialogue-systems`, `game-ai`, `fps-shooter`, `rpg`, `survival-crafting`, `tower-defense`, `visual-novel` | NPC, combat, dialogue, gearing or other genre loops are not the two-stranger linkage. |
| `godot-csharp`, Unity, Unreal, Roblox, web engines, Ebitengine, Bevy, Defold, LÖVE, pygame | Wrong engine, language or deployment target; keep Godot 4.7.2 and GDScript. |
| `godot-export`, `itch-publish`, `steam-publish` | Packaging and stores are not part of proving another crossing is worth playing. |
