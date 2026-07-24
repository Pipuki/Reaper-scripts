-- Отримуємо активний конверт
local envelope = reaper.GetSelectedEnvelope(0)

if envelope then
    reaper.Undo_BeginBlock()
    
    -- 1. Робимо конверт невидимим і вимикаємо його (це прибирає Automation Items)
    local _, chunk = reaper.GetEnvelopeStateChunk(envelope, "", false)
    
    -- Повністю очищуємо вміст чанка, залишаючи лише заголовок і вимкнений стан
    -- Це змушує Reaper "забути" про точки та Automation Items без діалогових вікон
    local env_header = chunk:match("(<%S+ENV)")
    if env_header then
        local new_env_chunk = env_header .. "\nACT 0\nVIS 0 1 1\n>"
        reaper.SetEnvelopeStateChunk(envelope, new_env_chunk, false)
    end

    -- 2. Тепер викликаємо видалення. 
    -- Оскільки конверт уже "порожній" і прихований, Reaper часто не питає підтвердження
    reaper.Main_OnCommand(40065, 0) -- Action: Envelope: Clear or remove envelope
    
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Remove Active Envelope", -1)
else
    -- Якщо конверт не вибрано, пробуємо знайти останній змінений
    reaper.defer(function() end)
end
