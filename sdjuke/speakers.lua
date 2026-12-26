-- Local Soundtrack Speaker control. Only attached peripherals are owned.

local M = {}

local sd
local ids = {}
local volume = 0.8
local range = 16

local function api()
  if sd then
    return sd
  end
  local ok, mod = pcall(require, "soundtrackdiscs")
  if ok then
    sd = mod
  end
  return sd
end

function M.available()
  return api() ~= nil
end

function M.refresh()
  ids = {}
  local names = peripheral.getNames()
  table.sort(names)
  for i = 1, #names do
    local name = names[i]
    if peripheral.getType(name) == "soundtrack_speaker" then
      ids[#ids + 1] = name
    end
  end
  return ids
end

function M.list()
  if #ids == 0 then
    M.refresh()
  end
  return ids
end

function M.count()
  return #M.list()
end

function M.setDefaults(vol, rng)
  if type(vol) == "number" then
    volume = math.max(0, math.min(1, vol))
  end
  if type(rng) == "number" then
    range = math.max(1, math.min(64, math.floor(rng)))
  end
end

function M.getDefaults()
  return volume, range
end

function M.owns(speakerId)
  if not speakerId then
    return false
  end
  local list = M.list()
  for i = 1, #list do
    if list[i] == speakerId then
      return true
    end
  end
  return false
end

local function each(fn)
  local list = M.refresh()
  if #list == 0 then
    return false, "no speakers found"
  end
  local lastErr
  local any = false
  for i = 1, #list do
    local ok, err = fn(list[i])
    if ok then
      any = true
    else
      lastErr = err
    end
  end
  if not any then
    return false, lastErr or "speaker unreachable"
  end
  return true
end

function M.play(songId, vol, rng)
  local mod = api()
  if not mod then
    return false, "soundtrackdiscs API missing"
  end
  songId = tonumber(songId)
  if not songId then
    return false, "song not found"
  end
  vol = vol or volume
  rng = rng or range
  return each(function(id)
    local r = mod.play(songId, id, vol, rng)
    if r and r.success then
      return true
    end
    return false, (r and r.error) or "play failed"
  end)
end

function M.stop()
  local mod = api()
  if not mod then
    return false, "soundtrackdiscs API missing"
  end
  local list = M.refresh()
  for i = 1, #list do
    mod.stop(list[i])
  end
  return true
end

function M.setVolume(vol)
  local mod = api()
  if not mod then
    return false, "soundtrackdiscs API missing"
  end
  vol = math.max(0, math.min(1, tonumber(vol) or volume))
  volume = vol
  return each(function(id)
    local r = mod.setVolume(id, vol)
    if r and r.success then
      return true
    end
    return false, (r and r.error) or "setVolume failed"
  end)
end

function M.setRange(rng)
  local mod = api()
  if not mod then
    return false, "soundtrackdiscs API missing"
  end
  rng = math.max(1, math.min(64, math.floor(tonumber(rng) or range)))
  range = rng
  return each(function(id)
    local r = mod.setRange(id, rng)
    if r and r.success then
      return true
    end
    return false, (r and r.error) or "setRange failed"
  end)
end

function M.nowPlaying()
  local mod = api()
  if not mod then
    return { isPlaying = false, error = "soundtrackdiscs API missing" }
  end
  local list = M.list()
  for i = 1, #list do
    local r = mod.getPlaying(list[i])
    if r and r.success and r.isPlaying then
      r.speakerId = list[i]
      r.speakers = #list
      r.volume = r.volume or volume
      r.range = r.range or range
      return r
    end
  end
  return {
    success = true,
    isPlaying = false,
    speakers = #list,
    volume = volume,
    range = range,
  }
end

function M.anyPlaying()
  local np = M.nowPlaying()
  return np and np.isPlaying
end

function M.getSong(songId)
  local mod = api()
  if not mod then
    return nil
  end
  local r = mod.getSong(songId)
  if r and r.success then
    return r.song
  end
  return nil
end

function M.search(query, limit)
  local mod = api()
  if not mod then
    return false, "soundtrackdiscs API missing"
  end
  query = tostring(query or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if query == "" then
    local r = mod.listSongs(1, limit or 25)
    if r and r.success then
      return true, r.songs or {}
    end
    return false, (r and r.error) or "catalog not ready"
  end
  local r = mod.search(query, limit or 25)
  if r and r.success then
    return true, r.songs or {}
  end
  return false, (r and r.error) or "search failed"
end

function M.catalogInfo()
  local mod = api()
  if not mod then
    return { success = false, error = "soundtrackdiscs API missing" }
  end
  return mod.getCatalogInfo()
end

return M
