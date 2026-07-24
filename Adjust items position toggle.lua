-- @description Force enable "Adjust position of items when changing swing"
-- @version 1.0
-- @author ChatGPT

local CMD = 41164 -- internal ID

-- отримати стан
local state = reaper.GetToggleCommandStateEx(1, CMD)

if state == 0 then
  reaper.Main_OnCommand(CMD, 0) -- enable
end

local new_state = reaper.GetToggleCommandStateEx(0, CMD)

if new_state == 1 then
  reaper.ShowConsoleMsg("✅ Adjust swing grid is now ENABLED\n")
else
  reaper.ShowConsoleMsg("❌ Adjust swing grid is still DISABLED\n")
end

