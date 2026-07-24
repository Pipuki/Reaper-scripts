------------------------------------------------
-- popup menu
------------------------------------------------

local function showMenu(content)

  local title = "Hidden gfx window for FX menu"

  gfx.init(title,0,0,0)

  local hwnd = reaper.JS_Window_Find(title,true)

  local offset = 10000

  if hwnd then
    reaper.JS_Window_Move(hwnd,-offset,-offset)
  end

  local mx,my = reaper.GetMousePosition()

  gfx.x = mx + offset
  gfx.y = my + offset

  local choice = gfx.showmenu(content)

  gfx.quit()

  return choice
end


------------------------------------------------
-- read FX folders
------------------------------------------------

local resource = reaper.GetResourcePath()
local folders = {}

for line in io.lines(resource.."/reaper-fxfolders.ini") do

  local id,name = line:match("Name(%d+)=(.+)")

  if id then
    folders[tonumber(id)] = {name=name,fx={}}
  end

end


------------------------------------------------
-- get all installed FX
------------------------------------------------

local fxlist = {}
local i = 0

while true do

  local retval,name = reaper.EnumInstalledFX(i)

  if not retval then break end

  table.insert(fxlist,name)

  i = i + 1

end


------------------------------------------------
-- простий розподіл FX по папках
-- (можна змінити правила)
------------------------------------------------

for _,fx in ipairs(fxlist) do

  local lower = fx:lower()

  if lower:find("eq") then
    table.insert(folders[0].fx,fx)

  elseif lower:find("compress") or lower:find("limit") then
    table.insert(folders[1].fx,fx)

  elseif lower:find("delay") then
    table.insert(folders[4].fx,fx)

  elseif lower:find("reverb") then
    table.insert(folders[5].fx,fx)

  end

end


------------------------------------------------
-- build menu
------------------------------------------------

local menu = ""
local map = {}

for id,folder in pairs(folders) do

  if folder.name then

    menu = menu .. ">"..folder.name.."|"

    for _,fx in ipairs(folder.fx) do

      menu = menu .. fx.."|"

      map[#map+1] = fx

    end

    menu = menu .. "<|"

  end

end


------------------------------------------------
-- show menu
------------------------------------------------

local choice = showMenu(menu)


------------------------------------------------
-- add FX
------------------------------------------------

if choice > 0 then

  local track = reaper.GetSelectedTrack(0,0)

  if track then

    local fx = map[choice]

    reaper.TrackFX_AddByName(track,fx,false,-1)

  end

end