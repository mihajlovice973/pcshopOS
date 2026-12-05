
local computer = require("computer")
local fs = require("filesystem")
local shell = require("shell")

local lib = {}

-- Поиск установочного носителя для программы.
function lib.locate(path)
  checkArg(1, path, "string")

  local locations = computer.getProgramLocations()

  if type(locations) ~= "table" then
    return nil
  end

  for _, lookup in ipairs(locations) do
    if type(lookup) == "table" and lookup[1] == path then
      return lookup[2]
    end
  end

  return nil
end

-- Вывод сообщения, если программа не найдена.
function lib.reportNotFound(path, reason)
  checkArg(1, path, "string")

  local resolved = shell.resolve(path)

  -- Запуск каталога невозможен.
  if resolved and fs.isDirectory(resolved) then
    io.stderr:write(path .. ": это каталог\n")
    return 126
  end

  -- Проверяем, доступна ли программа на установочном носителе.
  local loot = lib.locate(path)

  if loot then
    io.stderr:write(
      "Программа «" .. path .. "» не установлена.\n" ..
      "Чтобы установить её:\n" ..
      "1. Создайте дискету «" .. tostring(loot) .. 
      "» и вставьте её в компьютер.\n" ..
      "2. Выполните команду: install " .. tostring(loot) .. "\n"
    )
  elseif type(reason) == "string" then
    io.stderr:write(path .. ": " .. reason .. "\n")
  else
    io.stderr:write(path .. ": программа не найдена\n")
  end

  return 127
end

return lib
