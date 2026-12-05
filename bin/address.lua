
-- =========================================================
-- pcshopOS: ADDRESS — АДРЕС КОМПЬЮТЕРА
-- =========================================================
-- Назначение:
--   Получение уникального адреса компьютера OpenComputers.
--
-- Использование:
--   address [ПАРАМЕТРЫ]
--
-- Параметры:
--   --help       Показать справку.
--   --version    Показать версию команды.
--   --short      Короткий формат адреса.
--
-- =========================================================

local computer = require("computer")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  address [ПАРАМЕТРЫ]

Назначение:
  Показывает уникальный адрес текущего компьютера.

Параметры:
  --help       Показать эту справку.
  --version    Показать версию команды.
  --short      Короткий формат адреса.

Примеры:
  address
  address --short
  address --help
  address --version
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "address: ошибка: ",
    tostring(message),
    "\n"
  )
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options, reason = shell.parse(...)

if not args then
  writeError(reason or "не удалось разобрать параметры.")
  return 1
end

options = options or {}

if options.help then
  io.write(HELP)
  return 0
end

if options.version then
  io.write("address для pcshopOS, версия ", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

for key in pairs(options) do
  if key ~= "short" then
    writeError("неизвестный параметр: --" .. tostring(key))
    io.stderr:write("Используйте address --help для справки.\n")
    return 1
  end
end

if #args > 0 then
  writeError("команда не принимает позиционные аргументы.")
  io.stderr:write("Используйте address --help для справки.\n")
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ АДРЕСА
-- =========================================================

local success, address = pcall(computer.address)

if not success then
  writeError("не удалось получить адрес компьютера: " .. tostring(address))
  return 1
end

if type(address) ~= "string" or address == "" then
  writeError("компьютер вернул некорректный адрес.")
  return 1
end

-- =========================================================
-- ВЫВОД РЕЗУЛЬТАТА
-- =========================================================

if options.short then
  -- Короткий формат: первые 8 символов.
  io.write(address:sub(1, 8), "\n")
else
  io.write(address, "\n")
end

return 0
