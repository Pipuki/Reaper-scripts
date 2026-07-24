-- Quantize selected item ends to grid
-- Works even if Snap is OFF
-- Respects swing
-- Temporarily ignores item snap offset during calculation
-- Never quantizes end to item start or snap-offset start

local EPS = 1e-9
local SNAP_TOGGLE_ACTION = 1157 -- Options: Toggle snapping

local function is_same(a, b)
  return math.abs(a - b) < EPS
end

local function get_next_grid_right(time)
  local next_grid = reaper.BR_GetNextGridDivision(time)

  if not next_grid or next_grid <= time + EPS then
    next_grid = reaper.BR_GetNextGridDivision(time + 0.000001)
  end

  return next_grid
end

local function QuantizeItemEndSafe()

  local item_count = reaper.CountSelectedMediaItems(0)
  if item_count == 0 then return end

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  -- запамʼятовуємо стан Snap
  local snap_was_on = reaper.GetToggleCommandState(SNAP_TOGGLE_ACTION) == 1

  -- якщо Snap вимкнений — тимчасово вмикаємо
  if not snap_was_on then
    reaper.Main_OnCommand(SNAP_TOGGLE_ACTION, 0)
  end

  for i = 0, item_count - 1 do

    local item = reaper.GetSelectedMediaItem(0, i)

    if item then

      local pos  = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
      local len  = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
      local snap = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")

      local item_end = pos + len
      local snap_start = pos + snap

      -- тимчасово прибираємо snap offset,
      -- щоб REAPER не враховував його при snap-розрахунку
      reaper.SetMediaItemInfo_Value(item, "D_SNAPOFFSET", 0)

      local final = reaper.SnapToGrid(0, item_end)

      -- повертаємо snap offset назад
      reaper.SetMediaItemInfo_Value(item, "D_SNAPOFFSET", snap)

      -- не дозволяємо квантувати кінець item на початок item
      -- або на стартову snap-offset точку
      if is_same(final, pos) or is_same(final, snap_start) then
        final = get_next_grid_right(item_end)
      end

      local new_len = final - pos

      if new_len > EPS then
        reaper.SetMediaItemInfo_Value(item, "D_LENGTH", new_len)
      end

    end
  end

  -- повертаємо Snap у попередній стан
  if not snap_was_on then
    reaper.Main_OnCommand(SNAP_TOGGLE_ACTION, 0)
  end

  reaper.UpdateArrange()
  reaper.PreventUIRefresh(-1)
  reaper.Undo_EndBlock("Quantize item end to grid safe, ignore snap offset during calculation", -1)

end

QuantizeItemEndSafe()
