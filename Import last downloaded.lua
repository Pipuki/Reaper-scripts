-- ReaScript: Import latest file from Downloads folder into selected track
-- Без lfs, чисто через Windows dir + REAPER API

-- <<< Задай свій шлях до папки Downloads >>>
local downloads = [[D:\System\User folders Win\Downloads]]

-- Функція: отримати список файлів з датами через "dir"
local function getLatestFile(path)
    local cmd = 'dir /T:W /O:D /A:-D /B "' .. path .. '"' -- /T:W=час модифікації, /O:D=по даті, /A:-D=тільки файли
    local pipe = io.popen(cmd)
    if not pipe then return nil end

    local lastFile = nil
    for line in pipe:lines() do
        lastFile = line  -- останній у списку = найновіший
    end
    pipe:close()

    if lastFile then
        return path .. "\\" .. lastFile
    end
    return nil
end

-- Знаходимо останній файл
local file = getLatestFile(downloads)
if not file then
    reaper.ShowMessageBox("Не знайдено файлів у: " .. downloads, "Помилка", 0)
    return
end

-- Перевірка: є виділений трек?
local track = reaper.GetSelectedTrack(0, 0)
if not track then
    reaper.ShowMessageBox("Немає виділеного треку", "Помилка", 0)
    return
end

-- Імпортуємо файл
reaper.Undo_BeginBlock()
local cursor = reaper.GetCursorPosition()
local before = reaper.CountMediaItems(0)

reaper.InsertMedia(file, 0)

local after = reaper.CountMediaItems(0)
for i = before, after-1 do
    local item = reaper.GetMediaItem(0, i)
    if item then
        reaper.MoveMediaItemToTrack(item, track)
        reaper.SetMediaItemInfo_Value(item, "D_POSITION", cursor)
    end
end

reaper.Undo_EndBlock("Import latest download", -1)

