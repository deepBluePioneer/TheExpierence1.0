# SoundMix

The place where every sound in the game is balanced, replaced and fine tuned (place id 101923225332989, key `SoundMix` in `Places.lua`).

## Using it

1. Press Play in the SoundMix place. Each `SoundConfig` key has a stand, in a row per area. **E** plays or stops it from the stand, so distance is real, and selects it in the **Mixer** window (F4 hides and shows the windows).
2. Change its sliders, or click another recording under **Recordings**. To try one of your own, paste a Roblox audio id and press **Add to the list**. The game's owner (the group) must have permission to use that audio. No AI-generated audio.
3. Everything saves itself to the **draft** about 3 seconds after the last change.
4. **Scenes** plays sounds that happen together (chase, hiding, storm...) around a pad. Levels are copied from the game's code, so treat them as close, not exact.
5. To hear the draft in the real level, start a Chapter 1 playtest, press F4, open **Audio** and tick **Use draft**. While it's ticked, changes made there are saved to the draft too.
6. **Publish** makes the draft what players hear. Servers read it when they start, so running rounds don't change. **Undo publish** puts the mix before it back.

## How it works

| Part | Job |
|---|---|
| `Shared/SoundConfig.lua` | The keys and their default values |
| `SoundMixService` | Data store `SoundMix_v1`: `Draft` and `Published`, holding only what differs from `SoundConfig` |
| `Shared/SoundMixRules.lua` | Which fields can change, their ranges, and the checks on what clients send |
| `AudioController` | Lays the published mix (or the draft) over `SoundConfig`, including on sounds already playing |
| `SoundStageService` | Builds the stands and the scene pad when the place starts |
| `SoundMixController` | The stands' prompts and the Mixer window |
| `SoundConfig.Candidates` | Extra recordings to try, with source and licence |
| `Shared/SoundMixConfig.lua` | Settings of the tools: store name, save timing, stage layout, Mixer defaults |
| `Shared/SoundScenes.lua` | The scenes |

- If the data store can't be read, the game plays `SoundConfig`'s values.
- Two people can mix in different servers: a save only touches the keys that changed.
- Draft, publish and the rest work in Studio, and in live servers only for `DebugConfig.AllowedUserIds`.
- `Bus` and `Loop` stay in code, because features rely on them.
- SoundMix doesn't load player saves, so it can run next to a Chapter playtest.

## Code and data store

Published values win over `SoundConfig`: changing the same field in code does nothing until the published value is cleared. The Mixer says so on those sounds. To move a mix into code, copy the published values into `SoundConfig.lua`, add any new recordings to `assets/audio/CREDITS.md`, then reset those keys in the Mixer and publish.

## Why a data store and not ConfigService

Roblox recommends `ConfigService` for values tuned on live servers, but game code can only read it: changes are made in Creator Hub or through Open Cloud. The Mixer saves from inside a playtest, so it needs a data store.

## Testing

In Studio, set the Workspace attribute `SoundMixStore` to another store name before pressing Play and the real mix stays untouched. An empty string makes every read and save fail, to test the fallback. Remove it afterwards.
