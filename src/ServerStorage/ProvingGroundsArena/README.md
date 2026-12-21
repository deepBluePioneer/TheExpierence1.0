# ProvingGroundsArena

Rebuilds `Workspace.TestArena` of the BallMonsterProovingGrounds place from code. The 22 steps are the
Studio scripts that first built the arena on 2026-12-19, replayed in order. Each module returns a
function; run them in Edit, in order, after creating the `LabBrushedSteel` (generated) and `RawMeat`
MaterialVariants. After Step04, set `CanQuery = true` on every hand-made route's `Start` / `End` part.
