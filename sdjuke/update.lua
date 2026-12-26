-- Check GitHub for a newer jukebox build and install it.
-- Periodic checks are asynchronous so rednet heartbeats are not dropped.

local M = {}

M.REPO = "https://raw.githubusercontent.com/tencreator/tentwks-computer-craft-example/main"
M.FILES = {
  "install.lua",
  "sdjuke/version",
  "sdjuke/main.lua",
  "sdjuke/config.lua",
  "sdjuke/net.lua",
  "sdjuke/speakers.lua",
  "sdjuke/controller.lua",
  "sdjuke/node.lua",
  "sdjuke/ui.lua",
  "sdjuke/update.lua",
}

local job = nil

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function readFile(path)
  if not fs.exists(path) then
    return nil
  end
  local f = fs.open(path, "r")
  if not f then
    return nil
  end
  local body = f.readAll()
  f.close()
  return body
end

local function writeFile(path, body)
  local dir = fs.getDir(path)
  if dir ~= "" and not fs.exists(dir) then
    fs.makeDir(dir)
  end
  local f = fs.open(path, "w")
  if not f then
    return false, "could not write " .. path
  end
  f.write(body)
  f.close()
  return true
end

function M.localVersion()
  local raw = readFile("/sdjuke/version")
  if raw then
    return trim(raw)
  end
  return "0.0.0"
end

local function parseVersion(v)
  local parts = {}
  for n in tostring(v or ""):gmatch("%d+") do
    parts[#parts + 1] = tonumber(n) or 0
  end
  return parts
end

function M.isNewer(remote, localVer)
  local a = parseVersion(remote)
  local b = parseVersion(localVer)
  local n = math.max(#a, #b)
  for i = 1, n do
    local x = a[i] or 0
    local y = b[i] or 0
    if x > y then return true end
    if x < y then return false end
  end
  return false
end

local function download(url)
  if not http then
    return nil, "HTTP API is disabled"
  end
  local ok, err = http.checkURL(url)
  if not ok then
    return nil, err or "invalid URL"
  end
  local res, reqErr = http.get(url)
  if not res then
    return nil, reqErr or "download failed"
  end
  local body = res.readAll()
  res.close()
  if not body or body == "" then
    return nil, "empty response"
  end
  return body
end

function M.remoteVersion()
  local body, err = download(M.REPO .. "/sdjuke/version")
  if not body then
    return nil, err
  end
  local ver = trim(body)
  if ver == "" then
    return nil, "empty version"
  end
  return ver
end

function M.apply()
  local staged = {}
  for i = 1, #M.FILES do
    local rel = M.FILES[i]
    local body, err = download(M.REPO .. "/" .. rel)
    if not body then
      return false, rel .. ": " .. tostring(err)
    end
    staged[rel] = body
  end
  for i = 1, #M.FILES do
    local rel = M.FILES[i]
    local ok, err = writeFile("/" .. rel, staged[rel])
    if not ok then
      return false, err
    end
  end
  return true, M.localVersion()
end

-- Blocking check used only at boot, before the jukebox network starts.
function M.checkAndApply(opts)
  opts = opts or {}
  local localVer = M.localVersion()
  local remote, err = M.remoteVersion()
  if not remote then
    return false, err or "could not check for updates"
  end
  if not M.isNewer(remote, localVer) then
    return false, "up to date (" .. localVer .. ")"
  end
  if opts.checkOnly then
    return false, "update available: " .. remote
  end
  local ok, applyErr = M.apply()
  if not ok then
    return false, applyErr or "update failed"
  end
  return true, "updated to " .. remote
end

local function request(url)
  if not http then
    return false, "HTTP API is disabled"
  end
  local ok, err = http.checkURL(url)
  if not ok then
    return false, err or "invalid URL"
  end
  http.request(url)
  return true
end

local function startFileDownload()
  local rel = M.FILES[job.index]
  job.url = M.REPO .. "/" .. rel
  local ok, err = request(job.url)
  if not ok then
    job = nil
    return false, err
  end
  return true
end

function M.busy()
  return job ~= nil
end

-- Start a non-blocking version check. Results arrive through handleHttp().
function M.startCheck()
  if job then
    return false, "update already running"
  end
  job = {
    phase = "version",
    url = M.REPO .. "/sdjuke/version",
  }
  local ok, err = request(job.url)
  if not ok then
    job = nil
    return false, err
  end
  return true
end

local function finishApply()
  for i = 1, #M.FILES do
    local rel = M.FILES[i]
    local ok, err = writeFile("/" .. rel, job.staged[rel])
    if not ok then
      job = nil
      return false, err
    end
  end
  local remote = job.remote
  job = nil
  return true, "updated to " .. remote
end

-- Returns updated, message. updated is true when a reboot is needed.
function M.handleHttp(ev, url, bodyOrErr)
  if not job or url ~= job.url then
    if ev == "http_success" and bodyOrErr and bodyOrErr.close then
      bodyOrErr.close()
    end
    return false
  end

  if ev == "http_failure" then
    local err = bodyOrErr or "download failed"
    job = nil
    return false, err
  end

  local handle = bodyOrErr
  local body = handle.readAll()
  handle.close()
  if not body or body == "" then
    job = nil
    return false, "empty response"
  end

  if job.phase == "version" then
    local remote = trim(body)
    if remote == "" or not M.isNewer(remote, M.localVersion()) then
      job = nil
      return false, "up to date (" .. M.localVersion() .. ")"
    end
    job = {
      phase = "file",
      index = 1,
      staged = {},
      remote = remote,
    }
    local ok, err = startFileDownload()
    if not ok then
      return false, err
    end
    return false, "updating to " .. remote
  end

  job.staged[M.FILES[job.index]] = body
  job.index = job.index + 1
  if job.index > #M.FILES then
    return finishApply()
  end
  local ok, err = startFileDownload()
  if not ok then
    return false, err
  end
  return false, "updating"
end

return M
