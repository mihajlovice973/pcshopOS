
-- =========================================================
-- pcshopOS: CD — СМЕНА ТЕКУЩЕГО КАТАЛОГА
-- =========================================================
-- Назначение:
--   Изменение текущего рабочего каталога.
--
-- Использование:
--   cd [КАТАЛОГ]
--
-- Параметры:
--   -          Вернуться в предыдущий каталог.
--   --help     Показать справку.
--   --version  Показать версию.
--
-- =========================================================

local shell = require("shell")
local fs = require("filesystem")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  cd [КАТАЛОГ]

Назначение:
  Изменяет текущий рабочий каталог.

Параметры:
  -          Перейти в предыдущий каталог.
  --help     Показать эту справку.
  --version  Показать версию.

Если каталог не указан, выполняется переход
в домашний каталог из переменной HOME.

Примеры:
  cd
  cd /home
  cd documents
  cd ..
  cd -
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write("cd: ошибка: ", tostring(message), "\n")
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options, reason = shell.parse(...)

if not args or not options then
  writeError(reason or "не удалось разобрать параметры.")
  return 1
end

if options.help then
  io.write(HELP)
  return 0
end

if options.version then
  io.write("cd для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте cd --help для справки.\n")
  return 1
end

if #args > 1 then
  writeError("указано слишком много аргументов.")
  io.stderr:write("Используйте cd --help для справки.\n")
  return 1
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ЦЕЛЕВОГО КАТАЛОГА
-- =========================================================

local path
local verbose = false

if #args == 0 then
  path = os.getenv("HOME")

  if not path or path == "" then
    writeError("переменная HOME не задана.")
    return 1
  end

elseif args[1] == "-" then
  path = os.getenv("OLDPWD")
  verbose = true

  if not path or path == "" then
    writeError("переменная OLDPWD не задана.")
    return 1
  end

else
  path = args[1]
end

-- =========================================================
-- РАЗРЕШЕНИЕ ПУТИ
-- =========================================================

local success, resolved = pcall(shell.resolve, path)

if not success or not resolved then
  writeError("не удалось определить путь: " .. tostring(path))
  return 1
end

-- =========================================================
-- ПРОВЕРКА КАТАЛОГА
-- =========================================================

local exists, isDirectory = pcall(fs.isDirectory, resolved)

if not exists then
  writeError("не удалось проверить каталог: " .. tostring(resolved))
  return 1
end

if not isDirectory then
  writeError(tostring(path) .. ": каталог не существует.")
  return 1
end

-- =========================================================
-- СМЕНА РАБОЧЕГО КАТАЛОГА
-- =========================================================

local oldpwd = shell.getWorkingDirectory()

local changed, changeReason = shell.setWorkingDirectory(resolved)

if not changed then
  writeError(tostring(resolved) .. ": " ..
    tostring(changeReason or "не удалось сменить каталог."))
  return 1
end

-- Сохраняем предыдущий каталог только после успешного перехода.
if oldpwd then
  os.setenv("OLDPWD", oldpwd)
end

-- =========================================================
-- ВЫВОД НОВОГО ПУТИ
-- =========================================================

if verbose then
  local current = shell.getWorkingDirectory()

  if current then
    io.write(current, "\n")
  end
end

return 0
