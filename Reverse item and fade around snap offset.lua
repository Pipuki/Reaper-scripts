function main()

  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)

  local item_count = reaper.CountSelectedMediaItems(0)
  if item_count == 0 then return end

  -- Зберігаємо дані кожного item ДО reverse
  local items_data = {}

  for i = 0, item_count - 1 do
    local item = reaper.GetSelectedMediaItem(0, i)
    local take = reaper.GetActiveTake(item)

    if take ~= nil then
      local position = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
      local length   = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
      local snap     = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")

      items_data[i] = {
        item = item,
        abs_snap = position + snap,
        length = length,
        old_snap = snap
      }
    end
  end

  -- ОДИН reverse для всіх selected items
  reaper.Main_OnCommand(41051, 0)

  -- Тепер коригуємо snap offset і fades
  for i = 0, item_count - 1 do

    local data = items_data[i]
    if data ~= nil then

      local item = data.item
      local new_snap = data.length - data.old_snap

      -- snap offset
      reaper.SetMediaItemInfo_Value(item, "D_SNAPOFFSET", new_snap)
      reaper.SetMediaItemInfo_Value(item, "D_POSITION", data.abs_snap - new_snap)

      -- swap fades
      local j

      j = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN")
      reaper.SetMediaItemInfo_Value(item,"D_FADEINLEN",
        reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN"))
      reaper.SetMediaItemInfo_Value(item,"D_FADEOUTLEN", j)

      j = reaper.GetMediaItemInfo_Value(item, "D_FADEINDIR")
      reaper.SetMediaItemInfo_Value(item,"D_FADEINDIR",
        reaper.GetMediaItemInfo_Value(item, "D_FADEOUTDIR"))
      reaper.SetMediaItemInfo_Value(item,"D_FADEOUTDIR", j)

      j = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN_AUTO")
      reaper.SetMediaItemInfo_Value(item,"D_FADEINLEN_AUTO",
        reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN_AUTO"))
      reaper.SetMediaItemInfo_Value(item,"D_FADEOUTLEN_AUTO", j)

      j = reaper.GetMediaItemInfo_Value(item, "C_FADEINSHAPE")
      reaper.SetMediaItemInfo_Value(item,"C_FADEINSHAPE",
        reaper.GetMediaItemInfo_Value(item, "C_FADEOUTSHAPE"))
      reaper.SetMediaItemInfo_Value(item,"C_FADEOUTSHAPE", j)

    end
  end

  reaper.PreventUIRefresh(-1)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("Reverse items preserving snap offset and swapping fades", -1)

end

main()
