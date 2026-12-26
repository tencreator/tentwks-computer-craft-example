# Soundtrack Discs — CC: Tweaked Lua API

> **Status:** Approved / Implemented (NeoForge 1.21.1).  
> **Requires:** Soundtrack Discs + CC: Tweaked, NeoForge 1.21.1.  
> **Hardware:** one or more **Soundtrack Speaker** blocks (`soundtrackdiscs:speaker`). Stock CC speakers are not used.

## Quick start

```lua
local sd = require("soundtrackdiscs")

-- Adjacent speaker on the left (no custom name needed)
sd.play(42, "left")

-- Or discover speakers
local speakers = sd.listSpeakers()
if speakers.success and speakers.count > 0 then
  local id = speakers.speakers[1].id
  local hits = sd.search("never gonna", 5)
  if hits.success and #hits.songs > 0 then
    sd.play(hits.songs[1].id, id, 0.8, 24)
  end
end
```

## Concepts

### Module loading

```lua
local sd = require("soundtrackdiscs")
```

**Require-only** — there is no global `soundtrackdiscs`. Available whenever both mods are present. Catalog/play calls may still return errors if the catalog isn’t ready.

### Soundtrack Speaker block

- Peripheral type: `soundtrack_speaker`
- No disc slot — any catalog song can be played by id/slug
- Holds per-speaker volume / range / now-playing state
- Audio is Soundtrack Discs’ OGG stream at the block position (not CC DFPWM)

### `SPEAKER_ID` (always a string)

| Connection                 | Example `SPEAKER_ID`                                          |
| -------------------------- | ------------------------------------------------------------- |
| Adjacent                   | `"left"`, `"right"`, `"front"`, `"back"`, `"top"`, `"bottom"` |
| Any placed speaker         | `"x,y,z"` block position (e.g. `"10,64,-3"`)                  |
| Custom label (NBT `Label`) | `"hall"`, `"kitchen"`, …                                      |

`listSpeakers()` returns adjacent speakers under side names, plus other loaded speakers in the same dimension under their label / `x,y,z` id.

You can also use the peripheral directly (this always works for adjacent/wired CC attachments):

```lua
peripheral.wrap("left").play(42, 0.8, 24)
```

> **Note:** CC’s Lua-module computer API does not expose `getAvailablePeripheral`, so the
> `soundtrackdiscs` module resolves speakers by world position/sides rather than the peripheral table.

### Other identities

| Term        | Meaning                                         |
| ----------- | ----------------------------------------------- |
| `SONG_ID`   | Catalog disc number (`number`)                  |
| `SONG_SLUG` | Catalog slug (`string`)                         |
| `VOLUME`    | `0.0`–`1.0` (default `1.0`)                     |
| `RANGE`     | Hearing distance `1`–`64` blocks (default `16`) |

### Result style

Most methods return **one table**:

```lua
{ success = true, ... }
{ success = false, error = "speaker not found: kitchen" }
```

Exception: `isPlaying` uses `isPlaying` as the primary field (see below).

### Defaults for omitted volume/range on `play`

Uses that speaker’s last `setVolume` / `setRange` if set; otherwise `1.0` / `16`.

---

## Core playback API

### `play(songId, speakerId [, volume [, range]])`

Start or replace playback on a speaker.

| Arg         | Type   | Required | Default              | Limits                     |
| ----------- | ------ | -------- | -------------------- | -------------------------- |
| `songId`    | number | yes      | —                    | Must exist in catalog      |
| `speakerId` | string | yes      | —                    | Visible soundtrack speaker |
| `volume`    | number | no       | per-speaker or `1.0` | `0.0`–`1.0`                |
| `range`     | number | no       | per-speaker or `16`  | `1`–`64`                   |

```lua
{ success = true }
{ success = false, error = "song not found" }
```

Errors may include: `song not found`, `speaker not found: X`, `speaker unreachable`, `catalog not ready`, `invalid volume`, `invalid range`.

### `isPlaying(speakerId)`

```lua
{ isPlaying = true, song_id = 42 }
{ isPlaying = false }
{ isPlaying = false, error = "..." }  -- bad args / hard failure
```

### `stop(speakerId)`

```lua
{ success = true }                 -- also success if already idle
{ success = false, error = "..." }
```

### `getVolume(speakerId)` / `setVolume(speakerId, volume)`

```lua
{ success = true, volume = 0.8 }
{ success = true }                 -- setVolume
{ success = false, error = "..." }
```

`setVolume` applies live if playing, and stores the value for later `play` calls that omit volume.

### `getRange(speakerId)` / `setRange(speakerId, range)`

Same pattern as volume; range `1`–`64`.

---

## Speaker helpers

### `listSpeakers()`

```lua
{
  success = true,
  speakers = {
    {
      id = "hall",           -- SPEAKER_ID
      type = "soundtrack_speaker",
      isPlaying = true,
      song_id = 42,          -- nil if idle
      volume = 0.8,
      range = 32,
    },
  }
}
```

### `getPlaying(speakerId)`

Richer than `isPlaying`:

```lua
{
  success = true,
  isPlaying = true,
  song_id = 42,
  slug = "never-gonna-give-you-up",
  title = "Never Gonna Give You Up",
  artist = "Rick Astley",
  album = "Whenever You Need Somebody",
  volume = 0.8,
  range = 32,
  position = 12.5,   -- seconds elapsed (best-effort)
  duration = 213.0,  -- seconds if known; may be nil
}
-- idle:
{ success = true, isPlaying = false }
```

### `stopAll()`

Stops every soundtrack speaker this computer can reach.

```lua
{ success = true, stopped = 3 }
```

### `findSpeaker([preferPlaying])` — nice-to-have

Returns the first visible speaker (optionally preferring one that is playing). Easier than indexing `listSpeakers()`.

```lua
{ success = true, id = "left", isPlaying = false, volume = 1.0, range = 16 }
{ success = false, error = "no speakers found" }
```

### `playOnFirst(songId [, volume [, range]])` — nice-to-have

`findSpeaker()` + `play(...)`. Great for single-speaker setups.

```lua
{ success = true, speakerId = "left" }
{ success = false, error = "no speakers found" }
```

---

## Catalog / library API

Song table shape (shared):

```lua
{
  id = 42,
  slug = "never-gonna-give-you-up",
  title = "Never Gonna Give You Up",
  artist = "Rick Astley",
  album = "Whenever You Need Somebody",
  duration = 213.0,   -- seconds if known; may be nil
  rarity = "common",  -- if present in catalog; may be nil
}
```

### `getCatalogInfo()`

```lua
{ success = true, version = "...", songCount = 128, serverId = "..." }
```

### `getSongCount()`

```lua
{ success = true, count = 128 }
```

### `getSong(songId)`

```lua
{ success = true, song = { id = 42, ... } }
{ success = false, error = "song not found" }
```

### `findBySlug(slug)`

```lua
{ success = true, song = { id = 42, ... } }
{ success = false, error = "song not found" }
```

### `listSongs([offset [, limit]])`

| Arg      | Default       | Limits    |
| -------- | ------------- | --------- |
| `offset` | `1` (1-based) | —         |
| `limit`  | `50`          | max `100` |

```lua
{
  success = true,
  offset = 1,
  limit = 50,
  total = 128,
  songs = { { id = ..., slug = ..., title = ..., artist = ..., album = ... }, ... }
}
```

### `search(query [, limit])`

Case-insensitive match on title / artist / album / slug.

| Arg     | Default  | Limits       |
| ------- | -------- | ------------ |
| `query` | required | min length 1 |
| `limit` | `25`     | max `100`    |

```lua
{ success = true, query = "rick", songs = { ... } }
```

### `playSlug(slug, speakerId [, volume [, range]])`

Resolve slug → `play(id, ...)`.

### `searchAndPlay(query, speakerId [, volume [, range]])` — nice-to-have

Plays the first search hit. Handy for kiosk / voice-style scripts.

```lua
{ success = true, song_id = 42, title = "..." }
{ success = false, error = "no matching songs" }
```

### `listArtists([offset [, limit]])` — nice-to-have

```lua
{
  success = true,
  total = 40,
  artists = {
    { name = "Rick Astley", songCount = 3 },
  }
}
```

### `listAlbums([artist [, offset [, limit]]])` — nice-to-have

```lua
{
  success = true,
  total = 12,
  albums = {
    { name = "Whenever You Need Somebody", artist = "Rick Astley", songCount = 10 },
  }
}
```

### `listSongsByArtist(artist [, offset [, limit]])` — nice-to-have

### `listSongsByAlbum(album [, artist [, offset [, limit]]])` — nice-to-have

Same paged `songs` return shape as `listSongs`.

### `randomSong([filter])` — nice-to-have

```lua
-- filter optional: { artist = "...", album = "...", query = "..." }
{ success = true, song = { id = 42, ... } }
```

### `playRandom(speakerId [, filter [, volume [, range]]])` — nice-to-have

---

## Queue / playlist helpers (nice-to-have)

Per-speaker queue managed by the API (server-side). Makes radio-style programs much easier. **Max queue length: 50** songs per speaker (`queueAdd` fails with `queue full` when exceeded).

### `queueAdd(speakerId, songId)` / `queueAddSlug(speakerId, slug)`

```lua
{ success = true, queueSize = 3 }
{ success = false, error = "queue full" }
```

### `queueClear(speakerId)`

```lua
{ success = true }
```

### `queueList(speakerId)`

```lua
{
  success = true,
  songs = { { id = 1, ... }, { id = 2, ... } }
}
```

### `queuePlay(speakerId [, volume [, range]])`

Plays the next queued song; on natural end (best-effort), advances automatically if queue remains.

```lua
{ success = true, song_id = 1 }
{ success = false, error = "queue empty" }
```

### `skip(speakerId)` — nice-to-have

Stop current track and start the next queued song (or stop if queue empty).

```lua
{ success = true, song_id = 2 }           -- started next
{ success = true, stopped = true }        -- nothing left
```

---

## Events

Queued on computers that can observe that speaker (at least the computer that started playback).

| Event                            | Parameters                                              |
| -------------------------------- | ------------------------------------------------------- |
| `soundtrackdiscs_started`        | `speakerId, songId`                                     |
| `soundtrackdiscs_stopped`        | `speakerId, songId, reason`                             |
| `soundtrackdiscs_queue_advanced` | `speakerId, songId` (nice-to-have; when queue moves on) |

`reason` for stopped: `"stopped"` | `"replaced"` | `"ended"` | `"unloaded"` | `"skipped"`

`"ended"` is best-effort (depends on duration tracking). `"stopped"` / `"replaced"` / `"unloaded"` are guaranteed.

```lua
while true do
  local ev, speakerId, songId, reason = os.pullEvent("soundtrackdiscs_stopped")
  print(speakerId, songId, reason)
end
```

---

## Peripheral surface (companion)

The block also appears as a normal peripheral so CC discovery works:

```lua
peripheral.getType("left")           -- "soundtrack_speaker"
peripheral.isPresent("hall")         -- true
peripheral.find("soundtrack_speaker")
```

Playback control lives on the `soundtrackdiscs` **module** (so one API can target many speakers). Optional thin peripheral methods (nice-to-have mirrors):

| Peripheral method                   | Equivalent                                  |
| ----------------------------------- | ------------------------------------------- |
| `play(songId [, volume [, range]])` | `soundtrackdiscs.play(songId, thisId, ...)` |
| `stop()`                            | `soundtrackdiscs.stop(thisId)`              |
| `isPlaying()`                       | `soundtrackdiscs.isPlaying(thisId)`         |
| `getPlaying()`                      | `soundtrackdiscs.getPlaying(thisId)`        |
| `setVolume(v)` / `getVolume()`      | module equivalents                          |
| `setRange(r)` / `getRange()`        | module equivalents                          |

---

## Full examples

### Radio booth (search + play + volume)

```lua
local sd = require("soundtrackdiscs")

local speakers = sd.listSpeakers()
if not speakers.success or #speakers.speakers == 0 then
  printError(speakers.error or "no speakers")
  return
end

local speakerId = speakers.speakers[1].id
local hits = sd.search("rick", 10)
if not hits.success or #hits.songs == 0 then
  printError("nothing found")
  return
end

local song = hits.songs[1]
local r = sd.play(song.id, speakerId, 0.7, 24)
if not r.success then printError(r.error) return end

print("Now playing:", song.title, "-", song.artist)
sleep(15)
sd.setVolume(speakerId, 0.35)
```

### Multi-room

```lua
local sd = require("soundtrackdiscs")

sd.play(10, "lobby", 0.9, 32)
sd.play(11, "cafe", 0.5, 16)
sd.setRange("lobby", 48)

-- shut everything down at close
sd.stopAll()
```

### Wait until song ends (best-effort)

```lua
local sd = require("soundtrackdiscs")
sd.play(42, "left")

while true do
  local ev, speakerId, songId, reason = os.pullEvent("soundtrackdiscs_stopped")
  if speakerId == "left" then
    print("finished:", reason)
    break
  end
end
```

### One-liner single speaker

```lua
local sd = require("soundtrackdiscs")
sd.playOnFirst(42)                       -- nice-to-have
sd.searchAndPlay("never gonna", "left")  -- nice-to-have
```

---

## Error reference (common)

| `error` string                     | Meaning                                                    |
| ---------------------------------- | ---------------------------------------------------------- |
| `catalog not ready`                | Server catalog not loaded yet                              |
| `song not found`                   | Bad id/slug                                                |
| `speaker not found: X`             | No peripheral with that attachment name                    |
| `speaker unreachable`              | Name exists but isn’t a soundtrack speaker / lost mid-call |
| `no speakers found`                | None visible to this computer                              |
| `invalid volume` / `invalid range` | Out of bounds / non-finite                                 |
| `queue empty`                      | Queue play/skip with nothing queued                        |
| `queue full`                       | `queueAdd` when speaker already has 50 songs queued        |
| `no matching songs`                | Search/play helper found nothing                           |

---

## Proposed priority

| Priority           | APIs                                                                                                                                                                                                                 |
| ------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Must have (v1)** | `play`, `stop`, `isPlaying`, `get/setVolume`, `get/setRange`, `listSpeakers`, `getPlaying`, `getSong`, `listSongs`, `search`, `findBySlug`, `playSlug`, `getSongCount`, `getCatalogInfo`, events `started`/`stopped` |
| **Should have**    | `stopAll`, `findSpeaker`, `playOnFirst`, `searchAndPlay`, peripheral method mirrors                                                                                                                                  |
| **Nice to have**   | `listArtists` / `listAlbums` / by-artist / by-album, `randomSong` / `playRandom`, queue APIs + `skip`, `queue_advanced` event                                                                                        |

---

## Out of scope

- Stock `computercraft:speaker` playback
- DFPWM / `speaker.playAudio`
- Turtle/pocket upgrades
- Requiring a physical disc item in the speaker
- Fabric / non-1.21.1 (this pass)
