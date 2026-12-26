-- Rednet helpers for the Soundtrack jukebox.

local config = require("sdjuke.config")

local M = {}

M.PROTOCOL = config.PROTOCOL
M.HOSTNAME = config.HOSTNAME

function M.open()
  local opened = 0
  local names = peripheral.getNames()
  for i = 1, #names do
    local name = names[i]
    if peripheral.getType(name) == "modem" then
      if not rednet.isOpen(name) then
        rednet.open(name)
      end
      opened = opened + 1
    end
  end
  -- Pocket / turtle upgrades sit on left/right/back and are included above,
  -- but open the back side explicitly if present.
  if peripheral.getType("back") == "modem" and not rednet.isOpen("back") then
    rednet.open("back")
    opened = opened + 1
  end
  return opened
end

function M.isOpen()
  return rednet.isOpen()
end

function M.host()
  rednet.host(M.PROTOCOL, M.HOSTNAME)
end

function M.unhost()
  pcall(rednet.unhost, M.PROTOCOL)
end

function M.lookupNow()
  return rednet.lookup(M.PROTOCOL, M.HOSTNAME)
end

function M.send(id, msg)
  if not id or type(msg) ~= "table" then
    return false
  end
  msg.v = 1
  return rednet.send(id, msg, M.PROTOCOL)
end

function M.broadcast(msg)
  if type(msg) ~= "table" then
    return false
  end
  msg.v = 1
  return rednet.broadcast(msg, M.PROTOCOL)
end

function M.receive(timeout)
  local sender, msg = rednet.receive(M.PROTOCOL, timeout)
  if sender and type(msg) == "table" then
    return sender, msg
  end
  return nil
end

return M
