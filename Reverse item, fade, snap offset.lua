function main()

    reaper.Undo_BeginBlock()

    local itemcount = reaper.CountSelectedMediaItems(0)

    if itemcount > 0 then
        -- Reverse all selected takes
        reaper.Main_OnCommand(41051, 0) -- Item: Reverse active take

        for i = 0, itemcount - 1 do
            local item = reaper.GetSelectedMediaItem(0, i)
            local take = reaper.GetActiveTake(item)

            if take ~= nil then
                ----------------------------
                -- 1. SNAP OFFSET FIX
                ----------------------------
                local length     = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
                local snapoffset = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")
                local new_snap   = length - snapoffset
                reaper.SetMediaItemInfo_Value(item, "D_SNAPOFFSET", new_snap)

                ----------------------------
                -- 2. SWAP FADES
                ----------------------------
                -- fade in/out length
                local j = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN")
                reaper.SetMediaItemInfo_Value(item,"D_FADEINLEN", reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN"))
                reaper.SetMediaItemInfo_Value(item,"D_FADEOUTLEN", j)

                -- fade in/out dir
                j = reaper.GetMediaItemInfo_Value(item, "D_FADEINDIR")
                reaper.SetMediaItemInfo_Value(item,"D_FADEINDIR", reaper.GetMediaItemInfo_Value(item, "D_FADEOUTDIR"))
                reaper.SetMediaItemInfo_Value(item,"D_FADEOUTDIR", j)

                -- auto fade in/out
                j = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN_AUTO")
                reaper.SetMediaItemInfo_Value(item,"D_FADEINLEN_AUTO", reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN_AUTO"))
                reaper.SetMediaItemInfo_Value(item,"D_FADEOUTLEN_AUTO", j)

                -- fade shape
                j = reaper.GetMediaItemInfo_Value(item, "C_FADEINSHAPE")
                reaper.SetMediaItemInfo_Value(item,"C_FADEINSHAPE", reaper.GetMediaItemInfo_Value(item, "C_FADEOUTSHAPE"))
                reaper.SetMediaItemInfo_Value(item,"C_FADEOUTSHAPE", j)

            end -- if take
        end -- for items
    end

    reaper.Undo_EndBlock("Reverse items + swap fades + preserve snap offset", -1)
end

reaper.PreventUIRefresh(1)
main()
reaper.PreventUIRefresh(-1)
reaper.UpdateArrange()

