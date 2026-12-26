-- Central controller: zone registry, command routing, state broadcasts.

local net = require("sdjuke.net")
local speakers = require("sdjuke.speakers")

local M = {}

local ZONE_TIMEOUT = 30

local state = {
  zones = {},
  localZone = nil,
  cfg = nil,
  endedSongId = nil,
}

local function now()
  if os.epoch then
    return os.epoch("utc") / 1000
  end
  return os.clock()
end

local function copySong(song)
  if type(song) ~= "table" then
    return nil
  end
  return {
    id = song.id,
    slug = song.slug,
    title = song.title,
    artist = song.artist,
    album = song.album,
    duration = song.duration,
  }
end

local function snapshotZone(z)
  return {
    name = z.name,
    id = z.id,
    online = z.online and true or false,
    localZone = z.localZone and true or false,
    speakers = z.speakers or 0,
    volume = z.volume or 0.8,
    range = z.range or 16,
    playing = z.playing,
    queue = z.queue or {},
    song = copySong(z.song),
  }
end

function M.snapshot()
  local zones = {}
  local names = {}
  for name in pairs(state.zones) do
    names[#names + 1] = name
  end
  table.sort(names)
  for i = 1, #names do
    zones[#zones + 1] = snapshotZone(state.zones[names[i]])
  end
  return {
    t = "state",
    zones = zones,
    controllerId = os.getComputerID(),
  }
end

function M.broadcastState()
  net.broadcast(M.snapshot())
end

local function ensureZone(name, fields)
  local z = state.zones[name]
  if not z then
    z = {
      name = name,
      queue = {},
      online = true,
      volume = 0.8,
      range = 16,
      speakers = 0,
    }
    state.zones[name] = z
  end
  if fields then
    for k, v in pairs(fields) do
      z[k] = v
    end
  end
  z.lastSeen = now()
  z.online = true
  return z
end

local function resolveSong(songId)
  songId = tonumber(songId)
  if not songId then
    return nil
  end
  local song = speakers.getSong(songId)
  if song then
    return song
  end
  return { id = songId, title = "Song #" .. tostring(songId), artist = "" }
end

local function zoneList(target)
  local names = {}
  if target == nil or target == "*" or target == "all" then
    for name, z in pairs(state.zones) do
      if z.online then
        names[#names + 1] = name
      end
    end
  elseif type(target) == "table" then
    for i = 1, #target do
      names[#names + 1] = target[i]
    end
  else
    names[1] = tostring(target)
  end
  table.sort(names)
  return names
end

local function sendNode(z, msg)
  if not z then
    return false
  end
  if z.localZone then
    return M.applyLocal(msg)
  end
  if z.id then
    return net.send(z.id, msg)
  end
  return false
end

local function playOnZone(z, songId, enqueueOnly)
  local song = resolveSong(songId)
  if not song then
    return false, "song not found"
  end
  z.song = song
  if enqueueOnly then
    z.queue = z.queue or {}
    if z.playing then
      z.queue[#z.queue + 1] = song
      sendNode(z, { t = "node_cmd", action = "enqueue", song = song })
      return true
    end
  else
    -- Immediate play replaces current track; keep existing queue.
  end
  z.playing = true
  sendNode(z, {
    t = "node_cmd",
    action = "play",
    song = song,
    volume = z.volume,
    range = z.range,
  })
  return true
end

function M.applyLocal(msg)
  local z = state.localZone and state.zones[state.localZone]
  if not z then
    return false
  end
  local action = msg.action
  if action == "play" then
    local song = msg.song or resolveSong(msg.songId)
    if not song then
      return false
    end
    local ok = speakers.play(song.id, msg.volume or z.volume, msg.range or z.range)
    z.playing = ok and true or false
    z.song = song
    z.speakers = speakers.count()
    if ok then
      state.endedSongId = nil
    end
    return ok
  elseif action == "stop" then
    speakers.stop()
    z.playing = false
    z.song = nil
    return true
  elseif action == "skip" then
    speakers.stop()
    local nextSong = table.remove(z.queue, 1)
    if nextSong then
      return M.applyLocal({ action = "play", song = nextSong, volume = z.volume, range = z.range })
    end
    z.playing = false
    z.song = nil
    return true
  elseif action == "volume" then
    z.volume = msg.volume
    speakers.setVolume(z.volume)
    return true
  elseif action == "range" then
    z.range = msg.range
    speakers.setRange(z.range)
    return true
  elseif action == "enqueue" then
    z.queue = z.queue or {}
    local song = msg.song or resolveSong(msg.songId)
    if not song then
      return false
    end
    if not z.playing then
      return M.applyLocal({ action = "play", song = song, volume = z.volume, range = z.range })
    end
    z.queue[#z.queue + 1] = song
    return true
  elseif action == "clear_queue" then
    z.queue = {}
    return true
  end
  return false
end

function M.refreshLocal()
  if not state.localZone then
    return
  end
  local z = state.zones[state.localZone]
  if not z then
    return
  end
  speakers.refresh()
  z.speakers = speakers.count()
  local np = speakers.nowPlaying()
  if np and np.isPlaying then
    z.playing = true
    z.song = {
      id = np.song_id,
      slug = np.slug,
      title = np.title,
      artist = np.artist,
      album = np.album,
      duration = np.duration,
    }
    z.volume = np.volume or z.volume
    z.range = np.range or z.range
  elseif z.playing then
    -- Local speakers went idle without a skip/stop from us; leave flag for event handler.
  end
  z.lastSeen = now()
  z.online = true
end

function M.onLocalStopped(speakerId, songId, reason)
  if not state.localZone then
    return
  end
  if speakerId and not speakers.owns(speakerId) then
    -- Event ids can be labels/coords; still handle if nothing is playing.
    if speakers.anyPlaying() then
      return
    end
  end
  local z = state.zones[state.localZone]
  if not z then
    return
  end
  if reason == "replaced" or reason == "stopped" or reason == "skipped" then
    if reason ~= "skipped" then
      z.playing = speakers.anyPlaying()
      if not z.playing and reason == "stopped" then
        z.song = z.song
      end
    end
    return
  end
  if reason == "ended" or reason == "unloaded" then
    if songId and state.endedSongId == songId then
      return
    end
    state.endedSongId = songId
    speakers.stop()
    local nextSong = table.remove(z.queue, 1)
    if nextSong then
      M.applyLocal({ action = "play", song = nextSong, volume = z.volume, range = z.range })
    else
      z.playing = false
      z.song = nil
    end
    M.broadcastState()
  end
end

function M.command(cmd)
  if type(cmd) ~= "table" or not cmd.action then
    return false, "bad command"
  end
  local names = zoneList(cmd.zones or cmd.zone)
  if #names == 0 then
    return false, "no zones"
  end
  local action = cmd.action
  for i = 1, #names do
    local z = state.zones[names[i]]
    if z then
      if action == "play" then
        playOnZone(z, cmd.songId or (cmd.song and cmd.song.id), false)
      elseif action == "enqueue" then
        playOnZone(z, cmd.songId or (cmd.song and cmd.song.id), true)
      elseif action == "stop" then
        z.playing = false
        z.song = nil
        sendNode(z, { t = "node_cmd", action = "stop" })
      elseif action == "skip" then
        sendNode(z, { t = "node_cmd", action = "skip" })
      elseif action == "volume" then
        z.volume = math.max(0, math.min(1, tonumber(cmd.volume) or z.volume))
        sendNode(z, { t = "node_cmd", action = "volume", volume = z.volume })
      elseif action == "range" then
        z.range = math.max(1, math.min(64, math.floor(tonumber(cmd.range) or z.range)))
        sendNode(z, { t = "node_cmd", action = "range", range = z.range })
      elseif action == "clear_queue" then
        z.queue = {}
        sendNode(z, { t = "node_cmd", action = "clear_queue" })
      end
    end
  end
  M.refreshLocal()
  M.broadcastState()
  return true
end

function M.onMessage(sender, msg)
  if type(msg) ~= "table" then
    return
  end
  if msg.t == "hello" then
    if msg.role == "node" and type(msg.zone) == "string" then
      local z = ensureZone(msg.zone, {
        id = sender,
        speakers = msg.speakers or 0,
        volume = msg.volume or 0.8,
        range = msg.range or 16,
        localZone = false,
      })
      if type(msg.queue) == "table" then
        z.queue = msg.queue
      end
      net.send(sender, { t = "welcome", controllerId = os.getComputerID() })
      M.broadcastState()
    else
      net.send(sender, { t = "welcome", controllerId = os.getComputerID() })
      net.send(sender, M.snapshot())
    end
  elseif msg.t == "status" and type(msg.zone) == "string" then
    local z = ensureZone(msg.zone, {
      id = sender,
      speakers = msg.speakers or 0,
      volume = msg.volume,
      range = msg.range,
      playing = msg.playing and true or false,
      song = msg.song,
      queue = msg.queue or {},
      localZone = false,
    })
    z.lastSeen = now()
    M.broadcastState()
  elseif msg.t == "cmd" then
    local ok, err = M.command(msg)
    if not ok then
      net.send(sender, { t = "error", error = err or "command failed" })
    else
      net.send(sender, M.snapshot())
    end
  elseif msg.t == "ping" then
    net.send(sender, M.snapshot())
  end
end

function M.tick()
  local t = now()
  local changed = false
  for name, z in pairs(state.zones) do
    if not z.localZone and z.online and z.lastSeen and (t - z.lastSeen) > ZONE_TIMEOUT then
      z.online = false
      changed = true
    end
  end
  M.refreshLocal()
  if changed then
    M.broadcastState()
  end
end

function M.start(cfg)
  state.cfg = cfg
  state.zones = {}
  state.localZone = nil
  speakers.setDefaults(cfg.volume, cfg.range)
  speakers.refresh()
  if speakers.count() > 0 then
    local name = cfg.zone or "local"
    state.localZone = name
    ensureZone(name, {
      id = os.getComputerID(),
      localZone = true,
      speakers = speakers.count(),
      volume = cfg.volume,
      range = cfg.range,
      queue = {},
      playing = false,
    })
  end
  if net.open() > 0 then
    pcall(net.host)
    M.broadcastState()
  end
end

function M.getState()
  return M.snapshot()
end

function M.localZoneName()
  return state.localZone
end

return M
