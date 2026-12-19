# One reclaimed fitting

A new permanent repair yields at most one reclaimed fitting, for both players together. There is no balance. The fitting turns up at the mutual reveal, as one part on the landing rather than a reward tray. Both players may leave without doing anything. If one uses it, the two acts it can support are sheltered seats in both starting nooks, or a gutter that quiets water hammering through both nooks. The first choice that the town saves wins. It changes the starting nooks in this room for later people, not either participant's current route.

A fitting is not an account item, a bill anyone can make their partner pay, or a way to speed up the work. A later repair cannot add another to the slot. It is discarded on leaving the mutual landing or ending the job. If the town has already improved the room, there is no offer. Lanterns stay free and independent. Rendering an inherited improvement must not change routes, the brake, sight/sound cues that carry gameplay information, movement, gear, access, repair rules, or safety. Store just the room and the kind. No attribution, spend history, timer, tally, reward, or receipt for the next pair.

**Cut criterion:** If unprompted players do not notice that someone made their starting place more welcoming, and cannot say why they chose one improvement over the other, the fitting goes and we ship free lanterns and no currency.

## Integration

- `data/economy/improvements.json` defines the two designer-authored offers. `buy` carries the stable kind (`sheltered_seats` or `quiet_gutter`) in `def`; its actor still comes from the connection. The server decides presence at the reveal. It never reads a reveal flag or a result from the intent. No additional verb or effect op.
- A successful first-time `repair.commit` with a `reclaimed_fitting.choices` entry may create the ephemeral part; the save is checked first. `Fitting.advance` will clear the part on reveal departure. `Fitting.choices` provides the two available IDs/affordability only to a reveal-time presenter. It is not an inventory and must not be emitted before reveal.
- The spend path calls `TownStore.commit_landing_improvement(room, kind)`; only on success does the part disappear. `TownStore.landing_improvement(room)` supplies the anonymous result to future launches. The projection owner may send just the stable kind, never private fitting state.
- Service tabs, paid utility swaps/pins and legacy wallet offers are prototype-only. Live play keeps one free fitting choice and free survey readings, outside the shared fitting. No visible number at the landing.
- This builds the authoritative rules and data. Rendering or mixing each inherited nook improvement, and ensuring new players actually visit the repaired room's nooks, are integration and playtest work. A save record alone does not establish that anybody experienced the gesture.
