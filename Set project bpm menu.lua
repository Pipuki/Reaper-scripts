-- @description Set project BPM menu (keep edit cursor at same musical position and same screen position)
-- @version 1.0

local bpms = {
  {label = "100", val = 100},
  {label = "110", val = 110},
  {label = "120", val = 120},
  {label = "128", val = 128},
  {label = "140", val = 140},
  {label = "160", val = 160},
  {label = "172", val = 172},
  {label = "174", val = 174},
}

-------------------------------------------------------
-- build menu
-------------------------------------------------------

local function buildMenu(currentBPM)
  local menu = "#Set project bpm|"
  local map = {}
  local idx = 1

  for _, it in ipairs(bpms) do
    local mark = (math.floor(currentBPM + 0.5) == it.val) and "!" or ""
    menu = menu .. mark .. it.label .. "|"
    idx = idx + 1
    map[idx] = it.val
  end

  return menu, map
end

-------------------------------------------------------
-- save / restore cursor as musical position
-------------------------------------------------------

local function SaveState()
  local view_start, view_end = reaper.GetSet_ArrangeView2(0, false, 0, 0)
  local cursor_time = reaper.GetCursorPosition()
  local cursor_qn = reaper.TimeMap2_timeToQN(0, cursor_time)

  local span = view_end - view_start
  local ratio = 0.5

  if span > 0 then
    ratio = (cursor_time - view_start) / span
    if ratio < 0 then ratio = 0 end
    if ratio > 1 then ratio = 1 end
  end

  return {
    cursor_qn = cursor_qn,
    span = span,
    ratio = ratio
  }
end

local function RestoreState(state)
  if not state then return end

  local new_cursor_time = reaper.TimeMap2_QNToTime(0, state.cursor_qn)

  -- повертаємо edit cursor у ту саму музичну позицію
  reaper.SetEditCurPos(new_cursor_time, false, false)

  -- повертаємо arrange view так, щоб курсор був у тому самому місці екрана
  local new_start = new_cursor_time - (state.span * state.ratio)
  local new_end   = new_start + state.span

  if new_start < 0 then
    new_start = 0
    new_end = state.span
  end

  reaper.GetSet_ArrangeView2(0, true, 0, 0, new_start, new_end)
end

-------------------------------------------------------
-- main
-------------------------------------------------------

local currentBPM = reaper.Master_GetTempo()
local menu, map = buildMenu(currentBPM)
local choice = gfx.showmenu(menu)

if choice and map[choice] then
  local targetBPM = map[choice]
  local state = SaveState()

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  reaper.SetCurrentBPM(0, targetBPM, true)
  RestoreState(state)

  reaper.PreventUIRefresh(-1)
  reaper.UpdateTimeline()
  reaper.UpdateArrange()

  reaper.Undo_EndBlock("Set project BPM to " .. targetBPM, -1)
end

reaper.defer(function() end)
