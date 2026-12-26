-- Persistent settings for the Soundtrack jukebox suite.

local M = {}

M.PATH = "/sdjuke.cfg"
M.VERSION = "1.1.1"
M.PROTOCOL = "sd_jukebox"
M.HOSTNAME = "sd-controller"

local defaults = {
  role = nil,
  zone = "local",
  volume = 0.8,
  range = 16,
  controllerId = nil,
  autoUpdate = true,
}

local function copyDefaults()
  local t = {}
  for k, v in pairs(defaults) do
    t[k] = v
  end
  return t
end

function M.load()
  local cfg = copyDefaults()
  if not fs.exists(M.PATH) then
    return cfg
  end
  local f = fs.open(M.PATH, "r")
  if not f then
    return cfg
  end
  local raw = f.readAll()
  f.close()
  local parsed = textutils.unserialize(raw or "")
  if type(parsed) ~= "table" then
    return cfg
  end
  for k, v in pairs(parsed) do
    cfg[k] = v
  end
  if type(cfg.volume) ~= "number" then cfg.volume = defaults.volume end
  if type(cfg.range) ~= "number" then cfg.range = defaults.range end
  cfg.volume = math.max(0, math.min(1, cfg.volume))
  cfg.range = math.max(1, math.min(64, math.floor(cfg.range)))
  if type(cfg.zone) ~= "string" or cfg.zone == "" then
    cfg.zone = defaults.zone
  end
  if cfg.autoUpdate == nil then
    cfg.autoUpdate = true
  end
  return cfg
end

function M.save(cfg)
  local f = fs.open(M.PATH, "w")
  if not f then
    return false, "could not write " .. M.PATH
  end
  f.write(textutils.serialize(cfg))
  f.close()
  return true
end

function M.sanitizeZone(name)
  name = tostring(name or ""):lower():gsub("%s+", "_")
  name = name:gsub("[^%w_%-]", "")
  if name == "" then
    return nil
  end
  return name:sub(1, 16)
end

function M.isPocket()
  return pocket ~= nil
end

function M.hasModem()
  if peripheral.find("modem") then
    return true
  end
  return false
end

function M.hasMonitor()
  return peripheral.find("monitor") ~= nil
end

function M.speakerCount()
  local n = 0
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "soundtrack_speaker" then
      n = n + 1
    end
  end
  return n
end

function M.detectRole()
  local speakers = M.speakerCount()
  local modem = M.hasModem()
  local monitor = M.hasMonitor()
  if M.isPocket() then
    return "remote"
  end
  if speakers > 0 and modem then
    return "node"
  end
  if speakers > 0 and not modem then
    return "standalone"
  end
  if modem and monitor and speakers == 0 then
    return "kiosk"
  end
  if modem then
    return "controller"
  end
  return nil
end

return M
