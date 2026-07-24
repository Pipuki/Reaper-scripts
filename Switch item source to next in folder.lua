local r = reaper
------------------------------------------------------------
-- список файлів у папці
------------------------------------------------------------
local function GetFiles(path)
    local files = {}
    local i = 0
    while true do
        local file = r.EnumerateFiles(path, i)
        if not file then break end
        files[#files+1] = file
        i = i + 1
    end
    table.sort(files)
    return files
end

local function natural_sort(a,b)
  local function split(str)
    local t = {}
    for part in str:gmatch("%d+|%D+") do
      if tonumber(part) then
        t[#t+1] = tonumber(part)
      else
        t[#t+1] = part
      end
    end
    return t
  end
  local aa = split(a)
  local bb = split(b)
  for i = 1, math.max(#aa,#bb) do
    local av = aa[i]
    local bv = bb[i]
    if av == nil then return true end
    if bv == nil then return false end
    if av ~= bv then
      if type(av) == type(bv) then
        return av < bv
      else
        return type(av) == "number"
      end
    end
  end

  return a < b
end

reaper.Undo_BeginBlock()
------------------------------------------------------------
-- попередній файл у папці
------------------------------------------------------------
local function NextFile(filepath)
  if not filepath or filepath == "" then return end
  local folder   = filepath:match("(.+[\\/])")
  local filename = filepath:match("[^\\/]+$")
  if not folder then return end

  local files = GetFiles(folder)
  if not files or #files == 0 then return end

  -- Сортування за natural sort
  table.sort(files, natural_sort)

  local index
  for i,f in ipairs(files) do
    if f == filename then
      index = i
      break
    end
  end
  if not index then return end

  local next_index = index + 1
  if next_index > #files then next_index = 1 end  -- обертання на початок
  return folder .. files[next_index]
end
------------------------------------------------------------
-- заміна source через chunk
------------------------------------------------------------
local function ReplaceSourceChunk(take,newfile)
    local item = r.GetMediaItemTake_Item(take)
    local ok,chunk = r.GetItemStateChunk(item,"",false)
    if not ok then return end
    chunk = chunk:gsub('FILE ".-"','FILE "'..newfile..'"',1)
    r.SetItemStateChunk(item,chunk,false)
end
------------------------------------------------------------
-- MAIN
------------------------------------------------------------
local count = r.CountSelectedMediaItems(0)

for i = 0, count-1 do
    local item = r.GetSelectedMediaItem(0,i)
    local take = r.GetActiveTake(item)
    if take and not r.TakeIsMIDI(take) then
        local src = r.GetMediaItemTake_Source(take)
        local filepath = r.GetMediaSourceFileName(src,"")
        if not filepath or filepath == "" then goto continue end
        local old_len  = r.GetMediaSourceLength(src)
        local item_len = r.GetMediaItemInfo_Value(item,"D_LENGTH")
        local offset   = r.GetMediaItemTakeInfo_Value(take,"D_STARTOFFS")
        local b_reverse = r.GetMediaItemTakeInfo_Value(take,"B_REVERSE")
        local parent = r.GetMediaSourceParent(src)
        -- Перевірка reverse
        local is_reversed = (parent ~= nil) or (b_reverse == 1)
        local newfile = NextFile(filepath)
        if not newfile then goto continue end
        local new_src_temp = r.PCM_Source_CreateFromFile(newfile)
        local new_len = r.GetMediaSourceLength(new_src_temp)
        r.PCM_Source_Destroy(new_src_temp)
        local new_offset
        if is_reversed then
            ------------------------------------------------
            -- ЛОГІКА ДЛЯ REVERSE: рахунок від кінця
            ------------------------------------------------
            local visible_end = offset + item_len
            local dist_from_end = old_len - visible_end
            local new_visible_end = new_len - dist_from_end
            new_offset = new_visible_end - item_len
            ReplaceSourceChunk(take,newfile)
            take = r.GetActiveTake(item)
            r.SetMediaItemTakeInfo_Value(take,"D_STARTOFFS",new_offset)
            if not parent and b_reverse == 0 then
                r.SetMediaItemTakeInfo_Value(take,"B_REVERSE",1)
            end
        else
            ------------------------------------------------
            -- ЛОГІКА ДЛЯ NORMAL: рахунок від початку
            ------------------------------------------------
            new_offset = offset
            ReplaceSourceChunk(take,newfile)
            take = r.GetActiveTake(item)
            r.SetMediaItemTakeInfo_Value(take,"D_STARTOFFS",new_offset)
            r.SetMediaItemTakeInfo_Value(take,"B_REVERSE",0)
        end
        r.UpdateItemInProject(item)
    end
    ::continue::
end
local count = reaper.CountSelectedMediaItems(0)
for i = 0, count-1 do
  local item = reaper.GetSelectedMediaItem(0,i)
  local take = reaper.GetActiveTake(item)
  if take and not reaper.TakeIsMIDI(take) then
    local src = reaper.GetMediaItemTake_Source(take)
    local path = reaper.GetMediaSourceFileName(src,"")
    local name = path:match("([^\\/]+)%.%w+$")
    if name then
      reaper.GetSetMediaItemTakeInfo_String(take,"P_NAME",name,true)
    end
  end
end
reaper.Main_OnCommand(40441, 0)  -- Peaks: Rebuild peaks for selected items

r.PreventUIRefresh(-1)
r.UpdateArrange()
r.Undo_EndBlock("Switch source (separate reverse & normal logic)", -1)
