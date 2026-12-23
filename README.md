# Character Preload

Custom characters in **Your Only Move Is HUSTLE** load when you click them, so picking one can take a few seconds, while base characters are instant.

**Character Preload** loads the custom characters you usually pick in the background while the character select screen is open. When you click one, it's already loaded.

## Install

1. Download **[_CharPreload.zip](https://github.com/lopezey/CharacterPreload/releases/latest/download/_CharPreload.zip)** from the [latest release](https://github.com/lopezey/CharacterPreload/releases/latest). Don't unzip it.
2. Put it in the game's `mods` folder (for Steam: `steamapps/common/YourOnlyMoveIsHUSTLE/mods`).
3. Turn mods on in the game and restart it.

You'll need to download new versions yourself.

### From source

1. Build the zip: `python tools/pack_mod.py` (creates `_CharPreload.zip`), or zip the `_CharPreload` folder yourself so the zip contains the folder.
2. Put `_CharPreload.zip` in the game's `mods` folder (for Steam: `steamapps/common/YourOnlyMoveIsHUSTLE/mods`).
3. Turn mods on in the game and restart it.

`python tools/pack_mod.py <path to mods folder>` builds the zip and copies it there in one step.

## Features

- **Background preloading.** On the character select screen, your usual characters load on the game's own loading thread.
- **Your clicks come first.** A click only waits for the one character already loading, then runs ahead of the rest of the queue. The buttons stay clickable while preloads run, and the loading label only shows your own picks.
- **Memory limit.** A loaded character stays in video memory until the game closes, and big rosters add up fast (one 65-character roster came to about 11 GB of textures). Before preloading a character, the mod reads its texture and audio sizes from its cache file and stops once this session's characters reach the limit. Your clicks always load, and count toward the limit.
- **Only cached characters.** Characters you've never loaded before aren't preloaded in the background. Pick each once and it's eligible from then on.
- **Stays out of the way.** Background loads are dropped before anything that waits on the loading thread: starting a match, leaving the screen, loading a replay, or quitting. If you quit during a load, the game closes once that load finishes.
- **Smarter cache cleanup.** When the game marks a character cache as broken (the red "[!] Broken imports" warning or a "(broken)" portrait), the mod deletes just that cache at the next launch, before the game opens it. Healthy caches stay, so you don't need a mod that wipes every cache on exit.

## Mod Options

Open **Mod Options → Character Preload**.

- **Preload** defaults to **My usual characters**. **All that fit the memory limit** preloads everything until the limit is full. **Off** turns preloading off.
- **Usual characters to preload** ranges from 1 to 30 and defaults to 6. Your usual characters are ranked by how often and how recently you picked them.
- **Memory limit (GB)** ranges from 1 to 12 and defaults to 3. It's mostly video memory (VRAM), not system RAM: keep it well under your graphics card's memory.
- **Delete broken caches on next launch** is on by default.

## Online

It's client-side, so your opponent doesn't need it. It doesn't preload in online lobbies, because locking in and the host's start button wait on the loading thread.

## Compatibility notes

- Tested on game version 1.11.5. The mod replaces part of the game's character loading, so a game update can break it: if custom characters stop loading, turn it off and check for a new version.
- Built on Char Loader (built into the game): it replaces the character select's load queue (`start_char_load`, `_load_queue_worker`), and works with character mods that call `addCustomChar`.
- Chain-extends the character select screen with other mods, such as Your Only Select and Character Codex.
- Replaces CacheReset: turn that mod off, or it will still delete every cache on exit.

## Development

`python tools/run_tests.py [game folder]` runs the tests with the game's own engine (Godot 3.5.1). The game's files aren't in this repo: the script builds a sandbox from your install in your temp folder, stubs out the game's autoloads so nothing boots or touches your saves, and runs:

- `_check`: every script compiles, and chain-extends with Your Only Select and Character Codex if you have them.
- `_test`: the load queue, on real threads with fake characters (click priority, buttons, label, cancelling, replays).
- `_test_clean`: broken-cache cleanup only deletes listed caches inside the cache folder.
- `_test_budget`: the size estimate and the memory limit.

The game log (`%APPDATA%\YourOnlyMoveIsHUSTLE\logs\godot.log`) gets a line after each round of preloading, like `CharPreload: preloaded 5, skipped 12 over the 3 GB limit and 25 never loaded before; this session's characters use 2.9 GB`.
