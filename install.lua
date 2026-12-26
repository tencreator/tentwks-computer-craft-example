-- Soundtrack jukebox installer.
-- wget run https://raw.githubusercontent.com/tencreator/tentwks-computer-craft-example/main/install.lua

local REPO = "https://raw.githubusercontent.com/tencreator/tentwks-computer-craft-example/main"
local FILES = {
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
local STARTUP = "/startup"
local STARTUP_BODY = [[
-- Soundtrack jukebox
shell.setDir("/")
shell.run("/sdjuke/main.lua")
]]

local args = { ... }
local command = args[1] or "install"

local function say(msg)
  print(msg)
end

local function fail(msg)
  printError(msg)
end

local function ensureDir(path)
  local dir = fs.getDir(path)
  if dir ~= "" and not fs.exists(dir) then
    fs.makeDir(dir)
  end
end

local function writeFile(path, body)
  ensureDir(path)
  local f = fs.open(path, "w")
  if not f then
    return false, "could not write " .. path
  end
  f.write(body)
  f.close()
  return true
end

local function readFile(path)
  local f = fs.open(path, "r")
  if not f then
    return nil
  end
  local body = f.readAll()
  f.close()
  return body
end

local function findDiskRoot()
  if fs.exists("/disk/sdjuke/main.lua") or fs.exists("/disk/install.lua") then
    return "/disk"
  end
  for _, name in ipairs(fs.list("/")) do
    local root = "/" .. name
    if fs.isDir(root) and (fs.exists(root .. "/sdjuke/main.lua") or fs.exists(root .. "/install.lua")) then
      if name:match("^disk") then
        return root
      end
    end
  end
  return nil
end

local function download(url)
  if not http then
    return nil, "HTTP API is disabled. Enable http.enabled in CC: Tweaked config."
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

local function copyFromDisk(root)
  say("Installing from " .. root)
  for i = 1, #FILES do
    local rel = FILES[i]
    local src = root .. "/" .. rel
    if not fs.exists(src) then
      return false, "missing " .. src
    end
    local body = readFile(src)
    if not body then
      return false, "could not read " .. src
    end
    local ok, err = writeFile("/" .. rel, body)
    if not ok then
      return false, err
    end
    say("  " .. rel)
  end
  return true
end

local function downloadAll()
  say("Downloading from GitHub...")
  for i = 1, #FILES do
    local rel = FILES[i]
    write(rel .. " ... ")
    local body, err = download(REPO .. "/" .. rel)
    if not body then
      print("failed")
      return false, err
    end
    local ok, writeErr = writeFile("/" .. rel, body)
    if not ok then
      print("failed")
      return false, writeErr
    end
    print("ok")
  end
  return true
end

local function backupStartup()
  if not fs.exists(STARTUP) then
    return
  end
  local body = readFile(STARTUP) or ""
  if body:find("sdjuke", 1, true) then
    return
  end
  if not fs.exists("/startup.sdjuke.bak") then
    fs.copy(STARTUP, "/startup.sdjuke.bak")
    say("Backed up existing startup to /startup.sdjuke.bak")
  end
end

local function writeStartup()
  backupStartup()
  return writeFile(STARTUP, STARTUP_BODY)
end

local function speakerCount()
  local n = 0
  for _, name in ipairs(peripheral.getNames()) do
    if peripheral.getType(name) == "soundtrack_speaker" then
      n = n + 1
    end
  end
  return n
end

local function hasModem()
  return peripheral.find("modem") ~= nil
end

local function hasMonitor()
  return peripheral.find("monitor") ~= nil
end

local function detectRole()
  local speakers = speakerCount()
  local modem = hasModem()
  if pocket then
    return "remote"
  end
  if speakers > 0 and modem then
    return "node"
  end
  if speakers > 0 then
    return "standalone"
  end
  if modem and hasMonitor() then
    return "kiosk"
  end
  if modem then
    return "controller"
  end
  return "controller"
end

local function sanitizeZone(name)
  name = tostring(name or ""):lower():gsub("%s+", "_"):gsub("[^%w_%-]", "")
  if name == "" then
    return nil
  end
  return name:sub(1, 16)
end

local function ask(prompt, default)
  print(prompt)
  if default then
    write("[" .. default .. "] ")
  end
  write("> ")
  local line = read()
  if (not line or line == "") and default then
    return default
  end
  return line
end

local function setup()
  term.clear()
  term.setCursorPos(1, 1)
  print("Soundtrack Jukebox setup")
  print("")
  print("Computer #" .. os.getComputerID())
  print("Pocket: " .. (pocket and "yes" or "no"))
  print("Modem: " .. (hasModem() and "yes" or "no"))
  print("Monitor: " .. (hasMonitor() and "yes" or "no"))
  print("Speakers: " .. speakerCount())
  print("")

  local detected = detectRole()
  print("Detected role: " .. detected)
  print("1 controller  - central brain")
  print("2 node        - room speakers")
  print("3 remote      - pocket / handheld")
  print("4 kiosk       - wall screen")
  print("5 standalone  - local speakers only")
  local pick = ask("Role number", detected == "controller" and "1"
    or detected == "node" and "2"
    or detected == "remote" and "3"
    or detected == "kiosk" and "4"
    or "5")
  local roles = {
    ["1"] = "controller",
    ["2"] = "node",
    ["3"] = "remote",
    ["4"] = "kiosk",
    ["5"] = "standalone",
    controller = "controller",
    node = "node",
    remote = "remote",
    kiosk = "kiosk",
    standalone = "standalone",
  }
  local role = roles[pick] or detected

  local zone = "local"
  if role == "node" or role == "controller" or role == "standalone" then
    local defaultZone = role == "node" and "room1" or "local"
    zone = sanitizeZone(ask("Zone name", defaultZone)) or defaultZone
  end

  local cfg = {
    role = role,
    zone = zone,
    volume = 0.8,
    range = 16,
    autoUpdate = true,
  }
  local ok, err = writeFile("/sdjuke.cfg", textutils.serialize(cfg))
  if not ok then
    return false, err
  end
  say("Saved role " .. role .. (zone and (" / zone " .. zone) or ""))
  return true
end

local function uninstall()
  if fs.exists("/sdjuke") then
    fs.delete("/sdjuke")
  end
  if fs.exists("/sdjuke.cfg") then
    fs.delete("/sdjuke.cfg")
  end
  if fs.exists(STARTUP) then
    local body = readFile(STARTUP) or ""
    if body:find("sdjuke", 1, true) then
      fs.delete(STARTUP)
      if fs.exists("/startup.sdjuke.bak") then
        fs.move("/startup.sdjuke.bak", STARTUP)
      end
    end
  end
  say("Uninstalled Soundtrack Jukebox.")
end

local function installFiles()
  local disk = findDiskRoot()
  if disk and (command == "install" or command == "local") then
    local ok, err = copyFromDisk(disk)
    if ok then
      return true
    end
    say("Disk install failed: " .. tostring(err))
    say("Trying GitHub download...")
  end
  return downloadAll()
end

if command == "help" or command == "-h" or command == "--help" then
  print("Soundtrack Jukebox installer")
  print("install.lua           install / update")
  print("install.lua update    download latest files")
  print("install.lua setup     change role")
  print("install.lua uninstall remove files")
  return
end

if command == "uninstall" then
  uninstall()
  return
end

if command == "setup" then
  local ok, err = setup()
  if not ok then
    fail(err)
    return
  end
  writeStartup()
  say("Reboot to start.")
  return
end

term.clear()
term.setCursorPos(1, 1)
print("Soundtrack Jukebox")
print("Installer 1.1.2")
print("")

local alreadySetup = fs.exists("/sdjuke.cfg")
local ok, err = installFiles()
if not ok then
  fail(err or "install failed")
  fail("If HTTP is blocked, copy the repo onto a floppy disk and run install.lua from the disk.")
  return
end

if command == "update" or alreadySetup then
  writeStartup()
  print("")
  print("Updated. Config kept.")
  print("Rebooting...")
  sleep(1)
  os.reboot()
  return
end

ok, err = setup()
if not ok then
  fail(err or "setup failed")
  return
end

ok, err = writeStartup()
if not ok then
  fail(err or "could not write startup")
  return
end

print("")
print("Install complete.")
print("Rebooting...")
sleep(1)
os.reboot()
