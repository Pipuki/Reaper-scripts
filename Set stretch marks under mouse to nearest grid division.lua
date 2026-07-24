-- Create stretch marker on selected item under mouse at nearest grid division
-- Requires SWS Extension

local r = reaper

r.Undo_BeginBlock()
r.PreventUIRefresh(1)

-- Check SWS
if not r.BR_GetMouseCursorContext then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  r.ShowMessageBox("Потрібен SWS Extension для визначення позиції курсора миші.", "Помилка", 0)
  return
end

-- Get item under mouse
local mouse_x, mouse_y = r.GetMousePosition()
local item = r.GetItemFromPoint(mouse_x, mouse_y, true)

if not item then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  return
end

-- Only selected item
if not r.IsMediaItemSelected(item) then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  return
end

local take = r.GetActiveTake(item)

if not take then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  return
end

-- Get mouse project position
r.BR_GetMouseCursorContext()
local mouse_pos = r.BR_GetMouseCursorContext_Position()

if mouse_pos == -1 then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  return
end

-- Snap mouse position to nearest project grid division
local snapped_pos = r.SnapToGrid(0, mouse_pos)

-- Item bounds
local item_pos = r.GetMediaItemInfo_Value(item, "D_POSITION")
local item_len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
local item_end = item_pos + item_len

-- Do not create marker outside item
if snapped_pos < item_pos or snapped_pos > item_end then
  r.PreventUIRefresh(-1)
  r.Undo_EndBlock("Create stretch marker at nearest grid division", -1)
  return
end

-- Position inside item
local marker_pos_in_item = snapped_pos - item_pos

-- Add stretch marker
r.SetTakeStretchMarker(take, -1, marker_pos_in_item)

r.UpdateItemInProject(item)
r.PreventUIRefresh(-1)
r.Undo_EndBlock("Create stretch marker on selected item under mouse at nearest grid division", -1)
