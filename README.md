# Roblox Knit Game Template

Starter for new Roblox games: Rojo + Wally + Knit, with shared libraries in place.

## What's included
- `Packages/`: Wally packages (Knit, Signal, Trove, TableUtil, Promise, Iris, Input, Shake, PID, Timer, Sequent, PartCache, ImGizmo). Mapped to `ReplicatedStorage.Packages`.
- `CustomPackages/`: hand-picked libraries (ProfileService, Replica, Fusion, Zone, FastCast, BehaviorTree, CustomCamera, CutsceneService, Splines, GraphModules, Particles, PlayerAddedController, QuestLine, TeleportQueue). Mapped to `ReplicatedStorage.CustomPackages`.
- `node_modules/@quenty`: Loader, ServiceBag, TimeSyncService. Mapped to `ServerStorage.node_modules`.
- `src/`: Knit server and client runtimes, plus an example `HelloService` and `HelloController`.

## Start a new game
1. `git checkout template && git checkout -b <YourGame>`
2. `aftman install`, then `wally install` (only needed to update Packages)
3. Rename the project: `"name"` in `default.project.json`, `name` in `wally.toml`, and this README's title.
4. Optional: set `PlaceID` in `src/ServerScriptService/KnitServerRuntime.server.lua` and `src/StarterPlayerScripts/KnitClientRuntime.client.lua` so live servers only load code in that place.
5. `rojo serve`, then connect from the Rojo plugin in Studio.

Services go in `src/ServerStorage/ServerServices` (names must end in `Service`). Controllers go in `src/StarterPlayerScripts/ClientControllers` (names must end in `Controller`). Both are auto-loaded, including from subfolders.
