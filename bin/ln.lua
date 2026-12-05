
-- =========================================================
-- pcshopOS: LN — СОЗДАНИЕ СИМВОЛИЧЕСКИХ ССЫЛОК
-- =========================================================
-- Назначение:
--   Создаёт символическую ссылку на файл или каталог.
--
-- Использование:
--   ln <цель> [имя_ссылки]
--
-- Если имя ссылки не указано, ссылка создаётся
-- в текущем рабочем каталоге.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("ln: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  ln <цель> [имя_ссылки]

Назначение:
  Создаёт символическую ссылку на файл или каталог.

Аргументы:
  цель          Путь к файлу или каталогу.
  имя_ссылки    Путь, по которому будет создана ссылка.

Если имя ссылки не указано:
  Ссылка создаётся в текущем рабочем каталоге
  с именем целевого файла или каталога.

Параметры:
  -h, --help    Показать справку.
  --version     Показать версию.

Примеры:
  ln /home/data.txt
  ln /home/data.txt /home/shortcut
  ln /home/documents /home/docs
]])
end

local function resolvePath(path)
  local success, result = pcall(shell.resolve, path)

  if not success then
    return nil, result
  end

  if type(result) ~= "string" or result == "" then
    return nil, "не удалось определить путь."
  end

  return result
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.h or options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("ln для pcshopOS, версия ", VERSION, "\n")
  return 0
end

for name in pairs(options) do
  writeError("неизвестный параметр: -" .. tostring(name))
  return 1
end

if #args == 0 then
  writeError("не указана цель ссылки.")
  io.write("Использование: ln <цель> [имя_ссылки]\n")
  return 1
end

if #args > 2 then
  writeError("слишком много аргументов.")
  io.write("Использование: ln <цель> [имя_ссылки]\n")
  return 1
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ЦЕЛИ
-- =========================================================

local targetName = args[1]
local target, resolveError = resolvePath(targetName)

if not target then
  writeError(resolveError)
  return 1
end

-- Разрешаем создавать ссылки на отсутствующие цели,
-- если сама цель является символической ссылкой.
local success, exists = pcall(fs.exists, target)

if not success then
  writeError(exists)
  return 1
end

local linkCheckSuccess, isLink = pcall(fs.isLink, target)

if not linkCheckSuccess then
  writeError(isLink)
  return 1
end

if not exists and not isLink then
  writeError("'" .. targetName .. "': файл или каталог не существует.")
  return 1
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ПУТИ ССЫЛКИ
-- =========================================================

local linkPath

if args[2] then
  linkPath, resolveError = resolvePath(args[2])

  if not linkPath then
    writeError(resolveError)
    return 1
  end
else
  local success, workingDirectory = pcall(shell.getWorkingDirectory)

  if not success or type(workingDirectory) ~= "string" then
    writeError("не удалось определить рабочий каталог.")
    return 1
  end

  linkPath = fs.concat(workingDirectory, fs.name(target))
end

-- Если назначение является каталогом,
-- создаём ссылку внутри него.
local success, isDirectory = pcall(fs.isDirectory, linkPath)

if not success then
  writeError(isDirectory)
  return 1
end

if isDirectory then
  linkPath = fs.concat(linkPath, fs.name(target))
end

-- =========================================================
-- СОЗДАНИЕ ССЫЛКИ
-- =========================================================

local linkSuccess, result, reason = pcall(
  fs.link,
  targetName,
  linkPath
)

if not linkSuccess then
  writeError(result)
  return 1
end

if not result then
  writeError(reason or "не удалось создать символическую ссылку.")
  return 1
end

return 0
