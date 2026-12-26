-- Zone node: owns attached speakers and follows controller commands.

local net = require("sdjuke.net")
local speakers = require("sdjuke.speakers")

local M = {}

local state = {
  cfg = nil,
  controllerId = nil,
  queue = {},
  song = nil,
  playing = false,
  ignoreStop = false,
  endedSongId = nil,
}

local function songFromId(songId)
  local song = speakers.getSong(songId)
  if song then
    return song
  end
  return { id = songId, title = "Song #" .. tostring(songId), artist = "" }
end

function M.status()
  local np = speakers.nowPlaying()
  local playing = np and np.isPlaying
  local song = state.song
  if playing then
    song = {
      id = np.song_id,
      slug = np.slug,
      title = np.title,
      artist = np.artist,
      album = np.album,
      duration = np.duration,
    }
    state.song = song
    state.playing = true
  end
  local vol, rng = speakers.getDefaults()
  return {
    t = "status",
    role = "node",
    zone = state.cfg.zone,
    speakers = speakers.count(),
    volume = vol,
    range = rng,
    playing = playing and true or false,
    song = song,
    queue = state.queue,
  }
end

function M.hello()
  local vol, rng = speakers.getDefaults()
  local msg = {
    t = "hello",
    role = "node",
    zone = state.cfg.zone,
    speakers = speakers.count(),
    volume = vol,
    range = rng,
    queue = state.queue,
  }
  net.broadcast(msg)
end

function M.report()
  local msg = M.status()
  if state.controllerId then
    net.send(state.controllerId, msg)
  else
    net.broadcast(msg)
  end
end

local function playSong(song, vol, rng)
  if not song or not song.id then
    return false, "song not found"
  end
  state.ignoreStop = true
  local ok, err = speakers.play(song.id, vol, rng)
  state.ignoreStop = false
  if ok then
    state.song = song
    state.playing = true
    state.endedSongId = nil
  end
  return ok, err
end

local function playNext()
  local nextSong = table.remove(state.queue, 1)
  if nextSong then
    return playSong(nextSong)
  end
  state.playing = false
  state.song = nil
  return true
end

function M.apply(msg)
  local action = msg.action
  if action == "play" then
    local song = msg.song or songFromId(msg.songId)
    playSong(song, msg.volume, msg.range)
  elseif action == "stop" then
    state.ignoreStop = true
    speakers.stop()
    state.ignoreStop = false
    state.playing = false
    state.song = nil
  elseif action == "skip" then
    state.ignoreStop = true
    speakers.stop()
    state.ignoreStop = false
    playNext()
  elseif action == "volume" then
    speakers.setVolume(msg.volume)
    state.cfg.volume = msg.volume
  elseif action == "range" then
    speakers.setRange(msg.range)
    state.cfg.range = msg.range
  elseif action == "enqueue" then
    local song = msg.song or songFromId(msg.songId)
    if song then
      if not speakers.anyPlaying() then
        playSong(song)
      else
        state.queue[#state.queue + 1] = song
      end
    end
  elseif action == "clear_queue" then
    state.queue = {}
  end
  M.report()
end

function M.onStopped(speakerId, songId, reason)
  if state.ignoreStop then
    return
  end
  if speakerId and not speakers.owns(speakerId) and speakers.anyPlaying() then
    return
  end
  if reason == "replaced" or reason == "stopped" or reason == "skipped" then
    return
  end
  if reason == "ended" or reason == "unloaded" then
    if songId and state.endedSongId == songId then
      return
    end
    state.endedSongId = songId
    -- Keep multi-speaker rooms together: stop any remaining copies, then advance.
    state.ignoreStop = true
    speakers.stop()
    state.ignoreStop = false
    playNext()
    M.report()
  end
end

function M.onMessage(sender, msg)
  if type(msg) ~= "table" then
    return
  end
  if msg.t == "welcome" then
    state.controllerId = msg.controllerId or sender
  elseif msg.t == "node_cmd" then
    state.controllerId = sender
    M.apply(msg)
  end
end

function M.findController()
  -- Broadcast hello instead of blocking rednet.lookup, so the event loop stays live.
  M.hello()
  return state.controllerId
end

function M.start(cfg)
  state.cfg = cfg
  state.queue = {}
  state.song = nil
  state.playing = false
  speakers.setDefaults(cfg.volume, cfg.range)
  speakers.refresh()
  net.open()
  M.findController()
end

function M.tick()
  speakers.refresh()
  -- Re-announce so a rebooted controller can rediscover this zone.
  M.hello()
  M.report()
end

function M.getControllerId()
  return state.controllerId
end

function M.getLocalStatus()
  return M.status()
end

return M
