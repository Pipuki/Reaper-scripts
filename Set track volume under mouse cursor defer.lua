-- @description Set track volume under mouse cursor defer
-- @version 10.0

local r = reaper

if not r.ImGui_GetBuiltinPath then
  r.MB("ReaImGui not found", "Error", 0)
  return
end

if not r.JS_Window_Find then
  r.MB("JS_ReaScriptAPI not found", "Error", 0)
  return
end

package.path = r.ImGui_GetBuiltinPath() .. '/?.lua'
local ImGui = require('imgui')('0.9')

local WINDOW_TITLE  = "TCP Volume HUD V10"
local STATE_SECTION = "VOL_HUD_TCP_V10"

local ctx = ImGui.CreateContext(WINDOW_TITLE)
if not ctx then return end

------------------------------------------------------------
-- CONFIG
------------------------------------------------------------

local HUD_W = 60
local HUD_H = 60

-- Горизонтальна позиція HUD в зоні TCP.
-- Підібрати під свою тему: 70..140 зазвичай норм.
local HUD_X = 350

-- Вертикальний відступ над selected TCP
local HUD_OFFSET_Y = -300

local SHOW_TIME = 0.45

local OFFSCREEN_X = -32000
local OFFSCREEN_Y = -32000

------------------------------------------------------------
-- HELPERS
------------------------------------------------------------

local function enum(name, default)
  local v = ImGui[name]
  if type(v) == "function" then return v() end
  if type(v) == "number" then return v end
  return default or 0
end

local function rgba(r8, g8, b8, a8)
  return ImGui.ColorConvertDouble4ToU32(r8/255, g8/255, b8/255, a8/255)
end

local function read_state()
  local db = r.GetExtState(STATE_SECTION, "db")
  local ts = tonumber(r.GetExtState(STATE_SECTION, "ts"))
  local track_id = tonumber(r.GetExtState(STATE_SECTION, "track_id"))
  return db, ts, track_id
end

local function get_track_from_id(track_id)
  if not track_id or track_id < 1 then return nil end
  return r.GetTrack(0, track_id - 1)
end

local function get_tcp_hud_pos(track_id)
  local track = get_track_from_id(track_id)
  if not track then
    return OFFSCREEN_X, OFFSCREEN_Y
  end

  local tcp_y = r.GetMediaTrackInfo_Value(track, "I_TCPY")
  local tcp_h = r.GetMediaTrackInfo_Value(track, "I_TCPH")

  if not tcp_y or not tcp_h or tcp_h <= 0 then
    return OFFSCREEN_X, OFFSCREEN_Y
  end

  local main = r.GetMainHwnd()
  if not main then
    return OFFSCREEN_X, OFFSCREEN_Y
  end

  -- Беремо координати клієнтської області головного вікна REAPER
  local screen_x, screen_y = r.JS_Window_ClientToScreen(main, 0, 0)
  if not screen_x or not screen_y then
    return OFFSCREEN_X, OFFSCREEN_Y
  end

  local x = math.floor(screen_x + HUD_X - HUD_W * 0.5)
  local y = math.floor(screen_y + tcp_y - HUD_H - HUD_OFFSET_Y)

  return x, y
end

------------------------------------------------------------
-- JS WINDOW PATCH
------------------------------------------------------------

local hwnd = nil
local patched = false

local function ensure_hwnd()
  if hwnd and r.JS_Window_AddressFromHandle(hwnd) then return hwnd end
  hwnd = r.JS_Window_Find(WINDOW_TITLE, true)
  return hwnd
end

local function patch_hwnd()
  if patched then return end

  local h = ensure_hwnd()
  if not h then return end

  local style = r.JS_Window_GetLong(h, "STYLE")
  local ex    = r.JS_Window_GetLong(h, "EXSTYLE")
  if not style or not ex then return end

  local WS_CAPTION       = 0x00C00000
  local WS_THICKFRAME    = 0x00040000
  local WS_MINIMIZEBOX   = 0x00020000
  local WS_MAXIMIZEBOX   = 0x00010000
  local WS_SYSMENU       = 0x00080000

  local WS_EX_NOACTIVATE = 0x08000000
  local WS_EX_TOOLWINDOW = 0x00000080

  style = style & (~WS_CAPTION)
  style = style & (~WS_THICKFRAME)
  style = style & (~WS_MINIMIZEBOX)
  style = style & (~WS_MAXIMIZEBOX)
  style = style & (~WS_SYSMENU)

  ex = ex | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW

  r.JS_Window_SetLong(h, "STYLE", style)
  r.JS_Window_SetLong(h, "EXSTYLE", ex)
  r.JS_Window_Show(h, "SHOWNA")

  patched = true
end

local function move_hwnd(x, y)
  local h = ensure_hwnd()
  if not h then return end
  patch_hwnd()
  r.JS_Window_Move(h, x, y)
end

------------------------------------------------------------
-- DRAW
------------------------------------------------------------

local COL_BG     = rgba(0, 0, 0, 235)
local COL_BORDER = rgba(38, 38, 38, 255)
local COL_TEXT   = rgba(245, 245, 245, 255)

local function draw_hud(db_text)
  local dl = ImGui.GetWindowDrawList(ctx)
  local wx, wy = ImGui.GetWindowPos(ctx)

  local l = wx
  local t = wy
  local rgt = wx + HUD_W
  local btm = wy + HUD_H

  ImGui.DrawList_AddRectFilled(dl, l, t, rgt, btm, COL_BG, 12)
  ImGui.DrawList_AddRect(dl, l, t, rgt, btm, COL_BORDER, 12, 0, 1.0)

  local text = db_text .. " dB"
  local tw, th = ImGui.CalcTextSize(ctx, text)

  local tx = wx + (HUD_W - tw) * 0.5
  local ty = wy + (HUD_H - th) * 0.5 - 2

  ImGui.DrawList_AddText(dl, tx, ty, COL_TEXT, text)
end

------------------------------------------------------------
-- MAIN LOOP
------------------------------------------------------------

local function loop()
  if not ImGui.ValidatePtr(ctx, 'ImGui_Context*') then
    return
  end

  local db, ts, track_id = read_state()
  local now = r.time_precise()

  local should_show = db and ts and ((now - ts) <= SHOW_TIME)

  local x, y
  if should_show then
    x, y = get_tcp_hud_pos(track_id)
  else
    x, y = OFFSCREEN_X, OFFSCREEN_Y
  end

  ImGui.SetNextWindowPos(ctx, x, y, enum("Cond_Always", 0))
  ImGui.SetNextWindowSize(ctx, HUD_W, HUD_H, enum("Cond_Always", 0))

  local shown = ImGui.Begin(ctx, WINDOW_TITLE, true)
  if shown then
    patch_hwnd()
    move_hwnd(x, y)

    if should_show and db then
      draw_hud(db)
    end
  end
  ImGui.End(ctx)

  r.defer(loop)
end

loop()