-- @description Generate actions from ProjectTemplates folder
-- @version 1.2
-- @author ChatGPT
-- @about
--   Generates one action per .rpp file found in REAPER's ProjectTemplates folder.
--   Each generated action opens that project as a TEMPLATE, not as a normal project.
--   Old generated actions are removed and replaced automatically.

local r = reaper
local SECTION_MAIN = 0
local sep = package.config:sub(1,1)

--------------------------------------------------
-- PATHS
--------------------------------------------------
local resource_path  = r.GetResourcePath()
local templates_root = resource_path .. sep .. "ProjectTemplates"
local generated_root = resource_path .. sep .. "Scripts" .. sep .. "Generated_Open_Project_Templates"
local manifest_path  = generated_root .. sep .. "_manifest.txt"

--------------------------------------------------
-- HELPERS
--------------------------------------------------
local function msg(s)
  r.ShowConsoleMsg(tostring(s) .. "\n")
end

local function normalize_sep(path)
  return path:gsub("[/\\]", sep)
end

local function path_join(a, b)
  a = normalize_sep(a)
  b = normalize_sep(b)
  if a:sub(-1) == sep then return a .. b end
  return a .. sep .. b
end

local function file_exists(path)
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local function path_exists(path)
  local ok, _, code = os.rename(path, path)
  if ok then return true end
  if code == 13 then return true end -- access denied, but exists
  return false
end

local function ensure_dir(path)
  return r.RecursiveCreateDirectory(path, 0) == 1 or path_exists(path)
end

local function read_file(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local content = f:read("*a")
  f:close()
  return content
end

local function write_file(path, content)
  local f = io.open(path, "w")
  if not f then return false end
  f:write(content)
  f:close()
  return true
end

local function split_lines(s)
  local t = {}
  if not s or s == "" then return t end
  for line in s:gmatch("[^\r\n]+") do
    t[#t+1] = line
  end
  return t
end

local function sanitize_filename(name)
  name = name:gsub("[<>:\"/\\|%?%*]", "_")
  name = name:gsub("^%s+", "")
  name = name:gsub("%s+$", "")
  name = name:gsub("%.+$", "")
  if name == "" then name = "unnamed" end
  return name
end

local function enum_files(dir)
  local t = {}
  local i = 0
  while true do
    local f = r.EnumerateFiles(dir, i)
    if not f then break end
    t[#t+1] = f
    i = i + 1
  end
  return t
end

local function enum_subdirs(dir)
  local t = {}
  local i = 0
  while true do
    local d = r.EnumerateSubdirectories(dir, i)
    if not d then break end
    t[#t+1] = d
    i = i + 1
  end
  return t
end

--------------------------------------------------
-- TEMPLATE SCAN
--------------------------------------------------
local templates = {}

local function scan_templates(abs_dir, rel_dir)
  for _, file in ipairs(enum_files(abs_dir)) do
    if file:lower():match("%.rpp$") then
      local full_path = path_join(abs_dir, file)
      local rel_path = (rel_dir ~= "" and (rel_dir .. "/" .. file) or file)

      templates[#templates + 1] = {
        full_path = full_path,
        rel_path  = rel_path
      }
    end
  end

  for _, subdir in ipairs(enum_subdirs(abs_dir)) do
    local sub_abs = path_join(abs_dir, subdir)
    local sub_rel = (rel_dir ~= "" and (rel_dir .. "/" .. subdir) or subdir)
    scan_templates(sub_abs, sub_rel)
  end
end

local function sort_templates()
  table.sort(templates, function(a, b)
    return a.rel_path:lower() < b.rel_path:lower()
  end)
end

--------------------------------------------------
-- GENERATED SCRIPT CONTENT
--------------------------------------------------
local function make_action_title(rel_path_no_ext)
  return "Open project as template: " .. rel_path_no_ext
end

local function make_script_filename(rel_path_no_ext)
  return sanitize_filename("Open project as template - " .. rel_path_no_ext) .. ".lua"
end

local function make_script_content(template_full_path, title)
  local open_arg = "template:" .. template_full_path

  return string.format([[
-- @description %s
-- @version 1.0
-- @author ChatGPT
-- @about Auto-generated script. Opens a specific project as template.

reaper.Main_openProject(%q)
]], title, open_arg)
end

--------------------------------------------------
-- CLEANUP OLD GENERATED ACTIONS
--------------------------------------------------
local function remove_previous_generated()
  local old_manifest = read_file(manifest_path)
  local old_paths = split_lines(old_manifest)
  local count = #old_paths

  for i, script_path in ipairs(old_paths) do
    local commit = (i == count)
    r.AddRemoveReaScript(false, SECTION_MAIN, script_path, commit)
    os.remove(script_path)
  end
end

--------------------------------------------------
-- MAIN
--------------------------------------------------
if not path_exists(templates_root) then
  r.ShowMessageBox(
    "ProjectTemplates folder not found:\n" .. templates_root,
    "Error",
    0
  )
  return
end

if not ensure_dir(generated_root) then
  r.ShowMessageBox(
    "Could not create scripts folder:\n" .. generated_root,
    "Error",
    0
  )
  return
end

r.Undo_BeginBlock()

remove_previous_generated()
scan_templates(templates_root, "")
sort_templates()

if #templates == 0 then
  write_file(manifest_path, "")
  r.Undo_EndBlock("Regenerate project template actions", -1)
  r.ShowMessageBox(
    "No .rpp files found in:\n" .. templates_root,
    "Done",
    0
  )
  return
end

local new_script_paths = {}

for _, tpl in ipairs(templates) do
  local rel_no_ext = tpl.rel_path:gsub("%.rpp$", "")
  local title = make_action_title(rel_no_ext)
  local script_filename = make_script_filename(rel_no_ext)
  local script_full_path = path_join(generated_root, script_filename)
  local script_content = make_script_content(tpl.full_path, title)

  if write_file(script_full_path, script_content) then
    new_script_paths[#new_script_paths + 1] = script_full_path
  end
end

for i, script_path in ipairs(new_script_paths) do
  local commit = (i == #new_script_paths)
  r.AddRemoveReaScript(true, SECTION_MAIN, script_path, commit)
end

write_file(manifest_path, table.concat(new_script_paths, "\n"))

r.Undo_EndBlock("Regenerate project template actions", -1)

r.ShowMessageBox(
  "Generated actions: " .. tostring(#new_script_paths) ..
  "\n\nTemplates folder:\n" .. templates_root ..
  "\n\nGenerated scripts folder:\n" .. generated_root,
  "Done",
  0
)