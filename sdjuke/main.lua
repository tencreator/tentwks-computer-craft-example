-- Soundtrack jukebox entry point.

package.path = "/?.lua;/?/init.lua;" .. package.path

local config = require("sdjuke.config")
local net = require("sdjuke.net")
local speakers = require("sdjuke.speakers")
local controller = require("sdjuke.controller")
local node = require("sdjuke.node")
local ui = require("sdjuke.ui")
local update = require("sdjuke.update")

local cfg = config.load()

local function clear()
  term.setBackgroundColour(colours.black)
  term.setTextColour(colours.white)
  term.clear()
  term.setCursorPos(1, 1)
end

local function ask(prompt, default)
  clear()
  print(prompt)
  if default then
    print("Default: " .. default)
  end
  write("> ")
  local line = read()
  if (not line or line == "") and default then
    return default
  end
  return line
end

local function setupIfNeeded()
  if cfg.role then
    return
  end
  local detected = config.detectRole()
  clear()
  print("Soundtrack Jukebox setup")
  print("")
  print("Detected role: " .. tostring(detected or "unknown"))
  print("1 controller")
  print("2 node")
  print("3 remote")
  print("4 kiosk")
  print("5 standalone")
  local pick = ask("Choose role number", detected == "controller" and "1"
    or detected == "node" and "2"
    or detected == "remote" and "3"
    or detected == "kiosk" and "4"
    or detected == "standalone" and "5"
    or "1")
  local roles = { ["1"] = "controller", ["2"] = "node", ["3"] = "remote", ["4"] = "kiosk", ["5"] = "standalone" }
  cfg.role = roles[pick] or detected or "controller"
  if cfg.role == "node" or cfg.role == "controller" or cfg.role == "standalone" then
    local zone = config.sanitizeZone(ask("Zone name", cfg.role == "node" and "room1" or "local"))
    cfg.zone = zone or (cfg.role == "node" and "room1" or "local")
  end
  config.save(cfg)
end

local function needModem()
  if net.open() == 0 then
    clear()
    printError("No modem found.")
    print("Attach a wireless or ender modem.")
    print("Pocket computers need a modem upgrade.")
    return false
  end
  return true
end

local function sendRemote(cmd)
  cmd.t = "cmd"
  if cfg.controllerId then
    net.send(cfg.controllerId, cmd)
    return true
  end
  helloRemote()
  ui.setMessage("Looking for controller")
  return false
end

local function helloRemote()
  net.broadcast({ t = "hello", role = cfg.role })
  return cfg.controllerId ~= nil
end

setupIfNeeded()

if cfg.autoUpdate ~= false then
  clear()
  print("Soundtrack Jukebox " .. update.localVersion())
  print("Checking for updates...")
  local updated, msg = update.checkAndApply()
  if updated then
    print(msg)
    print("Rebooting...")
    sleep(1)
    os.reboot()
  elseif msg and not tostring(msg):find("up to date", 1, true) then
    print(msg)
    sleep(1)
  end
end

if not speakers.available() then
  clear()
  printError("soundtrackdiscs API not found.")
  print("Install Soundtrack Discs + CC: Tweaked.")
  return
end

ui.start(cfg.role, update.localVersion())

if cfg.role == "controller" then
  if not needModem() then return end
  controller.start(cfg)
  ui.setState(controller.getState())
elseif cfg.role == "node" then
  if not needModem() then return end
  if speakers.count() == 0 then
    clear()
    printError("No soundtrack speakers attached.")
    print("Place speakers next to the computer")
    print("or connect them with wired modems.")
    return
  end
  node.start(cfg)
  ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
elseif cfg.role == "standalone" then
  speakers.setDefaults(cfg.volume, cfg.range)
  speakers.refresh()
  if speakers.count() == 0 then
    clear()
    printError("No soundtrack speakers attached.")
    return
  end
  controller.start({
    role = "standalone",
    zone = cfg.zone or "local",
    volume = cfg.volume,
    range = cfg.range,
  })
  -- Standalone still uses controller local-zone playback, without requiring remotes.
  ui.setState(controller.getState())
elseif cfg.role == "remote" or cfg.role == "kiosk" then
  if not needModem() then return end
  helloRemote()
else
  clear()
  printError("Unknown role: " .. tostring(cfg.role))
  return
end

ui.draw()

local heartbeat = os.startTimer(2)
local redraw = os.startTimer(0.5)
local updateTimer = os.startTimer(600)

while true do
  local ev, a, b, c, d = os.pullEvent()

  if ev == "timer" and a == heartbeat then
    if cfg.role == "controller" then
      controller.tick()
      ui.setState(controller.getState())
    elseif cfg.role == "standalone" then
      controller.tick()
      ui.setState(controller.getState())
    elseif cfg.role == "node" then
      node.tick()
      ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
    else
      if not cfg.controllerId then
        helloRemote()
      else
        net.send(cfg.controllerId, { t = "ping" })
      end
    end
    heartbeat = os.startTimer(2)
    ui.draw()
  elseif ev == "timer" and a == updateTimer then
    if cfg.autoUpdate ~= false and not update.busy() then
      update.startCheck()
    end
    updateTimer = os.startTimer(600)
  elseif ev == "http_success" or ev == "http_failure" then
    local updated, msg = update.handleHttp(ev, a, b)
    if updated then
      ui.setMessage(msg or "Updated")
      ui.draw()
      sleep(1)
      os.reboot()
    elseif msg and msg ~= "" and not tostring(msg):find("up to date", 1, true) then
      ui.setMessage(msg)
      ui.draw()
    end
  elseif ev == "timer" and a == redraw then
    if cfg.role == "controller" or cfg.role == "standalone" then
      controller.refreshLocal()
      ui.setState(controller.getState())
    elseif cfg.role == "node" then
      ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
    end
    ui.draw()
    redraw = os.startTimer(0.5)
  elseif ev == "rednet_message" then
    local sender, msg, proto = a, b, c
    if proto == net.PROTOCOL and type(msg) == "table" then
      if cfg.role == "controller" then
        controller.onMessage(sender, msg)
        ui.setState(controller.getState())
      elseif cfg.role == "node" then
        node.onMessage(sender, msg)
        ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
      else
        if msg.t == "welcome" then
          cfg.controllerId = msg.controllerId or sender
          config.save(cfg)
        elseif msg.t == "state" then
          ui.setState(msg)
          ui.setMessage("")
        elseif msg.t == "error" then
          ui.setMessage(msg.error or "error")
        end
      end
    end
  elseif ev == "soundtrackdiscs_stopped" then
    if cfg.role == "controller" or cfg.role == "standalone" then
      controller.onLocalStopped(a, b, c)
      ui.setState(controller.getState())
    elseif cfg.role == "node" then
      node.onStopped(a, b, c)
      ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
    end
    ui.draw()
  elseif ev == "soundtrackdiscs_started" or ev == "peripheral" or ev == "peripheral_detach" then
    if cfg.role == "node" then
      speakers.refresh()
      node.report()
      ui.setNodeStatus(node.getLocalStatus(), node.getControllerId())
    elseif cfg.role == "controller" or cfg.role == "standalone" then
      speakers.refresh()
      controller.refreshLocal()
      ui.setState(controller.getState())
    end
    ui.handle(ev, a, b, c)
    ui.draw()
  else
    local cmd = ui.handle(ev, a, b, c)
    if cmd and cfg.role ~= "node" then
      if cfg.role == "controller" or cfg.role == "standalone" then
        controller.command(cmd)
        ui.setState(controller.getState())
      else
        sendRemote(cmd)
      end
    end
    ui.draw()
  end
end
