local r = reaper

local function GetItemSourceFileFromChunk(item)
    local ok, chunk = r.GetItemStateChunk(item, "", false)
    if not ok or not chunk then return "" end
    return chunk:match('\nFILE%s+"(.-)"') or ""
end

r.Undo_BeginBlock()

local selCount = r.CountSelectedMediaItems(0)
if selCount == 0 then return end

local refItem = r.GetSelectedMediaItem(0, 0)
if not refItem then return end

local refFile = GetItemSourceFileFromChunk(refItem)
local refLen = r.GetMediaItemInfo_Value(refItem, "D_LENGTH")
local refVol = r.GetMediaItemInfo_Value(refItem, "D_VOL")
local refFadeIn = r.GetMediaItemInfo_Value(refItem, "D_FADEINLEN")
local refFadeOut = r.GetMediaItemInfo_Value(refItem, "D_FADEOUTLEN")

local useLength = true
local useVolume = true
local useFadeIn = true
local useFadeOut = true

local lenTol = 0.01
local volTol = 0.01
local fadeTol = 0.001

r.SelectAllMediaItems(0, false)

local itemCount = r.CountMediaItems(0)
for i = 0, itemCount - 1 do
    local item = r.GetMediaItem(0, i)
    local file = GetItemSourceFileFromChunk(item)

    local match = (file ~= "" and file == refFile)

    if match and useLength then
        local len = r.GetMediaItemInfo_Value(item, "D_LENGTH")
        match = math.abs(len - refLen) <= lenTol
    end

    if match and useVolume then
        local vol = r.GetMediaItemInfo_Value(item, "D_VOL")
        match = math.abs(vol - refVol) <= volTol
    end

    if match and useFadeIn then
        local fadeIn = r.GetMediaItemInfo_Value(item, "D_FADEINLEN")
        match = math.abs(fadeIn - refFadeIn) <= fadeTol
    end

    if match and useFadeOut then
        local fadeOut = r.GetMediaItemInfo_Value(item, "D_FADEOUTLEN")
        match = math.abs(fadeOut - refFadeOut) <= fadeTol
    end

    if match then
        r.SetMediaItemSelected(item, true)
    end
end

r.UpdateArrange()
r.Undo_EndBlock("Select similar items", -1)
