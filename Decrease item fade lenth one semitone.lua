-- Скрипт для REAPER
-- Зменшує fade in/out вибраних айтемів у 12 разів (до 1/12 від попередньої довжини)

function main()
    local itemCount = reaper.CountSelectedMediaItems(0)

    if itemCount == 0 then return end

    for i = 0, itemCount - 1 do
        local item = reaper.GetSelectedMediaItem(0, i)

        -- Отримуємо поточні довжини фейдів
        local fadeInLen  = reaper.GetMediaItemInfo_Value(item, "D_FADEINLEN")
        local fadeOutLen = reaper.GetMediaItemInfo_Value(item, "D_FADEOUTLEN")

        -- Задаємо нові (1/12 від попередніх)
        local newFadeIn  = fadeInLen  / 0.943874
        local newFadeOut = fadeOutLen / 0.943874

        -- Записуємо зміни
        reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN", newFadeIn)
        reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", newFadeOut)
    end

    reaper.UpdateArrange()
end

reaper.Undo_BeginBlock()
main()
reaper.Undo_EndBlock("Зменшити fade in/out до 1/12", -1)

