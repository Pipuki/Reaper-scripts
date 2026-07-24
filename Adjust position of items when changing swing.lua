-- @description Swing Grid menu (popup under mouse, real separator)
-- @version 1.8

-------------------------------------------------------
-- helpers
-------------------------------------------------------

local swings = {
  {label = "Swing 10%", val = 0.10},
  {label = "Swing 20%", val = 0.20},
  {label = "Swing 30%", val = 0.30},
  {label = "Swing 40%", val = 0.40},
  {label = "Swing 50%", val = 0.50},
  {label = "Swing 60%", val = 0.60},
  {label = "OFF", val = 0.00},
}

-- nil-safe порівняння двох чисел
local function round_eq(a,b,eps)
  eps = eps or 0.0005
  a = tonumber(a) or 0.0
  b = tonumber(b) or 0.0
  return math.abs(a-b) < eps
end

-- побудова меню з підсвічуванням і нормальним роздільником
local function buildMenu(currentSwing)
  currentSwing = tonumber(currentSwing) or 0.0
  local menu = ""
  for i, it in ipairs(swings) do
    -- вставляємо роздільник перед OFF
    if it.label == "OFF" then
      menu = menu .. "|"
    end
    local mark = round_eq(currentSwing, it.val) and "!" or ""
    menu = menu .. mark .. it.label
    if i < #swings then menu = menu .. "|" end
  end
  return menu
end

-- встановлення swing та переміщення айтемів
local function SetSwing(targetSwing)
  local ok, division, swingmode, swingamt = reaper.GetSetProjectGrid(0, false)
  division = division or 0.25

  -- увімкнути Adjust Items When Changing Swing (41164) якщо вимкнено
  local prev_state = reaper.GetToggleCommandStateEx(0, 41164)
  local restore = false
  if prev_state == 0 then
    reaper.Main_OnCommand(41164, 0)
    restore = true
  end

  -- завжди залишаємо swing grid увімкненим (1)
  reaper.GetSetProjectGrid(0, true, division, 1, targetSwing)

  if restore then
    reaper.Main_OnCommand(41164, 0) -- відновлюємо попередній стан
  end

  reaper.UpdateArrange()
end

-------------------------------------------------------
-- popup меню під курсором
-------------------------------------------------------
local function showMenu(content)
  local title = "Hidden gfx window for Swing menu"
  gfx.init(title, 0, 0, 0, 30, 20)
  local hwnd = reaper.JS_Window_Find(title, true)
  local out = 0
  if hwnd then
    out = 7000
    reaper.JS_Window_Move(hwnd, -out, -out)
  end
  out = reaper.GetOS():find("OSX") and 0 or out
  gfx.x, gfx.y = gfx.mouse_x + out, gfx.mouse_y + out
  local choice = gfx.showmenu(content)
  gfx.quit()
  return choice
end

-------------------------------------------------------
-- main
-------------------------------------------------------
local _, _, _, currentSwing = reaper.GetSetProjectGrid(0, false)
currentSwing = tonumber(currentSwing) or 0.0

local menu = buildMenu(currentSwing)
local choice = showMenu(menu)

if choice and choice > 0 and choice <= #swings then
  local target = swings[choice].val
  reaper.Undo_BeginBlock()
  SetSwing(target)
  reaper.Undo_EndBlock("Set Swing Grid to "..(target*100).."%", -1)
end