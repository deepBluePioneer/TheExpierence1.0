# Feature clips

Asked to show a feature: play in Studio, put the character in front of it, film 5 to 20 seconds, send the clip.
Quick on purpose: no checks and no second take, unless `clip.sh` says SHORT.

## The routine
Calls are the Roblox Studio tools; the place is Chapter: 1 (`list_roblox_studios`).

1. **Once, before playing:** `execute_luau` in Edit: `workspace:SetAttribute("DemoMuseum", true)`. The museum is then always seed 35 with 10 rooms, which has a Theater and a Hatchery.
2. **Play** (`start_stop_play`). After a change to the code, stop and play again. Otherwise keep the playtest open between clips.
3. **For each clip,** in one message:
   1. `execute_luau`, Server, 120 s: `demo_ready.lua`, with `NAME` set
   2. `video_capture`, Client, `is_start = true`
   3. `execute_luau`, Server, 60 s: `demo_go.lua`
   4. `video_capture`, `is_start = false`
   5. `tools/studio-checks/clip.sh <name>`: the clip, as `recordings/<name>.mp4` (not in git)
   6. send that file
4. **When done:** stop, and in Edit `workspace:SetAttribute("DemoMuseum", nil)`. Else every playtest in this Studio has the demo museum.

If the user is in a playtest, ask first. Never save the place for this.
A clip is 30 seconds at most: the recorder stops there.
If the play tool is stuck, in Edit: `task.spawn(function() pcall(function() game:GetService("StudioTestService"):ExecutePlayModeAsync({}) end) end)`. It is no faster: about 9 seconds either way.

## The demos
`DemoConfig.lua` lists them (`List`). They also have buttons in the debug window (F4, "Demos").
`NAME` can be any place as well: `"Library, Carryable, 6"` is a painting in the Library for 6 seconds.

**Every new feature brings its own demo:** a line in `List`. What a step does is given by the service or controller it belongs to (`DemoService:On`, `DemoController:On`).

**Playing by keys:** a step `{ at, "Keys", "W 2; look 30 0 0.5; Space; wait 1" }` presses them for the player (`DemoPad.lua`).
Buttons of the screen's own UI don't hear those. Press them with Studio's real keys and mouse (`user_keyboard_input`, `user_mouse_input`).
