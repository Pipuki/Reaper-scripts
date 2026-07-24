-- Toggle float Monitor FX slot X (toolbar toggle)
-- Vladislav + ChatGPT

local MONITOR_FX_FLAG = 0x1000000
local SLOT = 4 -- <<< ЗМІНЮЄШ ТІЛЬКИ ЦЕ (1..8)
local fx_index = SLOT - 1

local master = reaper.GetMasterTrack(0)
local fx_id = fx_index | MONITOR_FX_FLAG

local hwnd = reaper.TrackFX_GetFloatingWindow(master, fx_id)

if hwnd then
    reaper.TrackFX_Show(master, fx_id, 2) -- close
    reaper.set_action_options(0)          -- toolbar OFF
else
    reaper.TrackFX_Show(master, fx_id, 3) -- open
    reaper.set_action_options(1)          -- toolbar ON
end

