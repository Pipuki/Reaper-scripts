-- @description Monitor FX menu (toggle/focus/close + bypass/delete)
-- @author Vladislav + ChatGPT
-- Requires: js_ReaScriptAPI

local MONITOR_FX_FLAG = 0x1000000
local MASTER = reaper.GetMasterTrack(0)
local FXINDEX = 0
local FOCUSED_WINDOW = nil

--------------------------------------------------
-- Utilities

local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

local function stripFXName(name)
    local segments = {}
    for seg in name:gmatch("[^/]+") do segments[#segments+1] = seg end
    name = segments[#segments] or name
    name = name:gsub("%([^()]*%)", "")
    name = name:gsub("(.-:)%s*", "")
    return trim(name)
end

local function fxHasFocus(hwnd)
    if not hwnd or not FOCUSED_WINDOW then return false end
    return reaper.JS_Window_GetTitle(hwnd) == reaper.JS_Window_GetTitle(FOCUSED_WINDOW)
end

--------------------------------------------------
-- Build Monitor FX list for menu

local function GetMonitorFXList()
    local list = ""
    for i = 0, 63 do
        local fx_id = i | MONITOR_FX_FLAG
        local ok, name = reaper.TrackFX_GetFXName(MASTER, fx_id, "")
        if not ok then break end

        name = stripFXName(name)
        -- bypass indicator
        if not reaper.TrackFX_GetEnabled(MASTER, fx_id) then
            name = "( " .. name .. " )"
        end

        list = list .. name .. "|"
    end
    return list ~= "" and list or nil
end

--------------------------------------------------
-- Show popup menu under cursor

local function showPopup(menu)
    local title = "Hidden Monitor FX Menu"
    gfx.init(title, 0, 0, 0, 30, 20)

    local hwnd = reaper.JS_Window_Find(title, true)
    if hwnd then
        reaper.JS_Window_Move(hwnd, -10000, -10000) -- ховаємо вікно
    end

    -- координати курсору
    local x, y = gfx.mouse_x, gfx.mouse_y
    -- переміщуємо gfx-вікно так, щоб меню з’явилось під курсором
    if not reaper.GetOS():match("OSX") then
        reaper.JS_Window_Move(hwnd, x - 7000, y - 7000)
        gfx.x, gfx.y = 7000, 7000
    else
        reaper.JS_Window_Move(hwnd, x, y)
        gfx.x, gfx.y = 0, 0
    end

    FXINDEX = gfx.showmenu(menu)
    gfx.quit()
end

--------------------------------------------------
-- Actions

local function toggleFloat(fx_index)
    local fx_id = fx_index | MONITOR_FX_FLAG

    -- повертає true якщо FX відкритий (floating)
    local is_open = reaper.TrackFX_GetOpen(MASTER, fx_id)

    if not is_open then
        -- FX закритий → відкриваємо
        reaper.TrackFX_Show(MASTER, fx_id, 3)
    else
        -- FX відкритий → закриваємо
        reaper.TrackFX_Show(MASTER, fx_id, 2)
    end
end


local function toggleBypass(fx_index)
    local fx_id = fx_index | MONITOR_FX_FLAG
    local state = reaper.TrackFX_GetEnabled(MASTER, fx_id)
    reaper.TrackFX_SetEnabled(MASTER, fx_id, not state)
end

local function deleteFX(fx_index)
    local fx_id = fx_index | MONITOR_FX_FLAG
    reaper.TrackFX_Delete(MASTER, fx_id)
end

--------------------------------------------------
-- Main

local function main()
    FOCUSED_WINDOW = reaper.JS_Window_GetForeground()

    local menu = GetMonitorFXList()
    if not menu then return end

    showPopup(menu)

    if FXINDEX > 0 then
        local idx = FXINDEX - 1
        local ctrl  = reaper.JS_Mouse_GetState(4)
        local shift = reaper.JS_Mouse_GetState(8)

        if ctrl == 4 and shift == 0 then
            deleteFX(idx)
        elseif shift == 8 then
            toggleBypass(idx)
        else
            toggleFloat(idx)
        end
    end
end

main()

