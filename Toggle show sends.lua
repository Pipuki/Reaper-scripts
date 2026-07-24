-- IDs екшенів
local action1 = 40557 -- Mixer: Toggle show sends (when size permits)
local action2 = 40677 -- Options: Show sends in TCP (when size permits)

-- Отримуємо стан екшенів
local state1 = reaper.GetToggleCommandState(action1)
local state2 = reaper.GetToggleCommandState(action2)

-- Визначаємо бажаний новий стан
local new_state
if state1 == 1 and state2 == 1 then
    new_state = 0
elseif state1 == 0 and state2 == 0 then
    new_state = 1
else
    -- Якщо різні — беремо стан другого екшену (action2)
    new_state = state2
end

-- Застосовуємо новий стан
if new_state == 1 then
    if state1 == 0 then reaper.Main_OnCommand(action1, 0) end
    if state2 == 0 then reaper.Main_OnCommand(action2, 0) end
else
    if state1 == 1 then reaper.Main_OnCommand(action1, 0) end
    if state2 == 1 then reaper.Main_OnCommand(action2, 0) end
end

-- === Toggle state для скрипта ===
local _, _, sectionID, cmdID = reaper.get_action_context()
-- Стан ON тільки якщо обидва увімкнені
local toggle_state = (reaper.GetToggleCommandState(action1) == 1 and reaper.GetToggleCommandState(action2) == 1) and 1 or 0
reaper.SetToggleCommandState(sectionID, cmdID, toggle_state)
reaper.RefreshToolbar2(sectionID, cmdID)

