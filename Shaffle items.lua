-- Random shuffle with optional time selection and snap offset quantize
-- Vladislav REAPER Script

function QuantizeItemToGrid_SnapOffsetBased(item)
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local snapOffset = reaper.GetMediaItemInfo_Value(item, "D_SNAPOFFSET")
    local snapPos = pos + snapOffset

    -- Враховуємо всі snap settings REAPER, включно з swing
    local snapped = reaper.SnapToGrid(0, snapPos, true) 

    local shift = snapped - snapPos
    reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos + shift)
end

function ShuffleItemsInTimeSelection(items, ts_start, ts_end)
    local positions = {}
    for _, item in ipairs(items) do
        local itemStart = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
        local itemEnd = itemStart + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        positions[item] = {itemStart, itemEnd}
    end

    local shuffled = {}
    for item, _ in pairs(positions) do table.insert(shuffled, item) end

    -- Перемішуємо
    math.randomseed(os.time())
    for i = #shuffled, 2, -1 do
        local j = math.random(i)
        shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
    end

    -- Присвоюємо нові позиції випадково всередині time selection
    for _, item in ipairs(shuffled) do
        local len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
        local track = reaper.GetMediaItem_Track(item)
        local newPos = ts_start + math.random() * (ts_end - ts_start - len)
        reaper.SetMediaItemInfo_Value(item, "D_POSITION", newPos)
        reaper.SetMediaItemInfo_Value(item, "B_LOOPSRC", 1) -- без зміни треку
        QuantizeItemToGrid_SnapOffsetBased(item)
    end
end

function ShuffleItemsByRelativePosition(items)
    -- групуємо айтеми по треках
    local trackItems = {}
    for _, item in ipairs(items) do
        local track = reaper.GetMediaItem_Track(item)
        if not trackItems[track] then trackItems[track] = {} end
        table.insert(trackItems[track], item)
    end

    math.randomseed(os.time())

    for track, tItems in pairs(trackItems) do
        -- зберігаємо початкові позиції
        local positions = {}
        for _, item in ipairs(tItems) do
            table.insert(positions, reaper.GetMediaItemInfo_Value(item, "D_POSITION"))
        end
        -- перемішуємо позиції
        for i = #positions, 2, -1 do
            local j = math.random(i)
            positions[i], positions[j] = positions[j], positions[i]
        end
        -- присвоюємо назад айтеми
        for idx, item in ipairs(tItems) do
            reaper.SetMediaItemInfo_Value(item, "D_POSITION", positions[idx])
            QuantizeItemToGrid_SnapOffsetBased(item)
        end
    end
end

-- Головна логіка
reaper.Undo_BeginBlock()
local ts_start, ts_end = reaper.GetSet_LoopTimeRange(false, false, 0, 0, false)
local itemCount = reaper.CountSelectedMediaItems(0)
if itemCount == 0 then
    reaper.ShowMessageBox("Не вибрано жодного елемента!", "Помилка", 0)
else
    local items = {}
    for i = 0, itemCount - 1 do table.insert(items, reaper.GetSelectedMediaItem(0, i)) end
    if ts_end > ts_start then
        -- режим time selection
        ShuffleItemsInTimeSelection(items, ts_start, ts_end)
    else
        -- режим без time selection
        ShuffleItemsByRelativePosition(items)
    end
end
reaper.UpdateArrange()
reaper.Undo_EndBlock("Shuffle items (with snap offset quantize)", -1)