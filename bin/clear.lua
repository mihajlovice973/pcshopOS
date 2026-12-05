
-- =========================================================
-- pcshopOS: CLEAR — ОЧИСТКА ТЕРМИНАЛА
-- =========================================================
-- Назначение:
--   Очистка экрана терминала.
--
-- Использование:
--   clear [ПАРАМЕТРЫ]
--
-- Параметры:
--   --help       Показать справку.
--   --version    Показать версию.
--
-- =========================================================

local tty = require("tty")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  clear [ПАРАМЕТРЫ]

Назначение:
  Очищает экран терминала pcshopOS.

Параметры:
  --help       Показать эту справку.
  --version    Показать версию.

Примеры:
  clear
  clear --help
  clear --version

Примечание:
  Команда очищает экран, но не удаляет историю
  командной оболочки и системные журналы.
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write("clear: ошибка: ", tostring(message), "\n")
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
  io.write("clear для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте clear --help для справки.\n")
  return 1
end

if #args > 0 then
  writeError("команда не принимает дополнительные аргументы.")
  return 1
end

-- =========================================================
-- ОЧИСТКА ТЕРМИНАЛА
-- =========================================================

local success, result = pcall(tty.clear)

if not success then
  writeError(result)
  return 1
end

return 0
