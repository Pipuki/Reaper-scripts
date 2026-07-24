-- @description Dynamic Split preset keyboard probe
-- @version 1.0

local TARGET_INDEX = 1 -- 0-based: 0=first, 1=second, 2=third ...

local function msg(s)
  reaper.ShowConsoleMsg(tostring(s) .. "\n")
end

reaper.ClearConsole()

local function ptr_to_int(v)
  if v == nil then return nil end
  if type(v) == "number" then return v end
  local s = tostring(v)
  local hex = s:match("([%x]+)$")
  if hex then return tonumber(hex, 16) end
  return tonumber(s)
end

local function get_class(hwnd)
  return reaper.JS_Window_GetClassName(hwnd) or ""
end

local function get_id(hwnd)
  return ptr_to_int(reaper.JS_Window_GetLongPtr(hwnd, "ID"))
end

local function list_all_top()
  local t = {}
  local _, csv = reaper.JS_Window_ListAllTop()
  if not csv or csv == "" then return t end
  csv = csv .. ","
  for addr in csv:gmatch("(.-),") do
    local hwnd = reaper.JS_Window_HandleFromAddress(addr)
    if hwnd then t[#t+1] = hwnd end
  end
  return t
end

local function list_all_child(parent)
  local t = {}
  local _, csv = reaper.JS_Window_ListAllChild(parent)
  if not csv or csv == "" then return t end
  csv = csv .. ","
  for addr in csv:gmatch("(.-),") do
    local hwnd = reaper.JS_Window_HandleFromAddress(addr)
    if hwnd then t[#t+1] = hwnd end
  end
  return t
end

local function find_child(parent, want_class, want_id)
  for _, ch in ipairs(list_all_child(parent)) do
    if get_class(ch) == want_class and get_id(ch) == want_id then
      return ch
    end
  end
  return nil
end

local function is_dynsplit(hwnd)
  if not hwnd or get_class(hwnd) ~= "#32770" then return false end
  return find_child(hwnd, "ComboBox", 1000)
     and find_child(hwnd, "Button", 1)
     and find_child(hwnd, "Button", 2)
     and find_child(hwnd, "Button", 4)
end

local function find_dynsplit()
  for _, hwnd in ipairs(list_all_top()) do
    if is_dynsplit(hwnd) then return hwnd end
  end
  return nil
end

local dlg = find_dynsplit()
if not dlg then
  msg("Dynamic Split dialog not found.")
  return
end

local combo = find_child(dlg, "ComboBox", 1000)
local apply = find_child(dlg, "Button", 4)
if not combo or not apply then
  msg("Combo or Apply not found.")
  return
end

msg("Dynamic Split dialog: " .. tostring(dlg))
msg("ComboBox: " .. tostring(combo))
msg("Apply button: " .. tostring(apply))

local CB_SHOWDROPDOWN = 0x014F
local BM_CLICK        = 0x00F5
local WM_KEYDOWN      = 0x0100
local WM_KEYUP        = 0x0101

local VK_HOME   = 0x24
local VK_DOWN   = 0x28
local VK_RETURN = 0x0D

local function send_key(hwnd, vk)
  reaper.JS_WindowMessage_Send(hwnd, WM_KEYDOWN, vk, 0, 0, 0)
  reaper.JS_WindowMessage_Send(hwnd, WM_KEYUP,   vk, 0, 0, 0)
end

if reaper.JS_Window_SetFocus then
  reaper.JS_Window_SetFocus(combo)
end

reaper.JS_WindowMessage_Send(combo, CB_SHOWDROPDOWN, 1, 0, 0, 0)

reaper.defer(function()
  if reaper.JS_Window_SetFocus then
    reaper.JS_Window_SetFocus(combo)
  end

  msg("Sending HOME")
  send_key(combo, VK_HOME)

  for i = 1, TARGET_INDEX do
    msg("Sending DOWN " .. i)
    send_key(combo, VK_DOWN)
  end

  msg("Sending RETURN")
  send_key(combo, VK_RETURN)

  reaper.defer(function()
    msg("Clicking Apply")
    reaper.JS_WindowMessage_Send(apply, BM_CLICK, 0, 0, 0, 0)
  end)
end)
