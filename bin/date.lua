
-- =========================================================
-- pcshopOS: DATE — ДАТА И ВРЕМЯ
-- =========================================================
-- Назначение:
--   Отображение текущей даты и времени.
--
-- Использование:
--   date [ПАРАМЕТРЫ] [+ФОРМАТ]
--
-- Параметры:
--   -u, --utc       Использовать время UTC.
--   -I, --iso       Формат ISO 8601.
--   -R, --rfc       Формат RFC 2822.
--       --help      Показать справку.
--       --version   Показать версию.
--
-- =========================================================

local shell = require("shell")

local VERSION = "1.1.0"

local HELP = [[
Использование:
  date [ПАРАМЕТРЫ] [+ФОРМАТ]

Назначение:
  Показывает текущую дату и время системы.

Параметры:
  -u, --utc       Отображать время UTC.
  -I, --iso       Формат ISO 8601.
  -R, --rfc       Формат RFC 2822.
      --help      Показать справку.
      --version   Показать версию.

Форматы:
  %Y  Год
  %m  Месяц
  %d  День
  %H  Часы
  %M  Минуты
  %S  Секунды
  %F  Дата (ГГГГ-ММ-ДД)
  %T  Время (ЧЧ:ММ:СС)
  %A  День недели
  %B  Название месяца

Примеры:
  date
  date -u
  date -I
  date -R
  date +%d.%m.%Y
  date +%H:%M:%S
  date +%F

Примечание:
  Часовой пояс зависит от системных часов OpenComputers.
]]

local function writeError(message)
  io.stderr:write("date: ошибка: ", tostring(message), "\n")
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
  io.write("date для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local function takeOption(shortName, longName)
  local value = options[shortName]

  if value == nil then
    value = options[longName]
  end

  options[shortName] = nil
  options[longName] = nil

  return value
end

local utc = takeOption("u", "utc")
local iso = takeOption("I", "iso")
local rfc = takeOption("R", "rfc")

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте date --help для справки.\n")
  return 1
end

-- =========================================================
-- ПРОВЕРКА ФОРМАТА
-- =========================================================

if iso and rfc then
  writeError("параметры -I и -R нельзя использовать одновременно.")
  return 1
end

if #args > 1 then
  writeError("указано слишком много аргументов.")
  return 1
end

local customFormat

if #args == 1 then
  customFormat = args[1]

  if customFormat:sub(1, 1) ~= "+" then
    writeError("формат должен начинаться с символа '+'.")
    return 1
  end

  customFormat = customFormat:sub(2)
end

-- =========================================================
-- ПОЛУЧЕНИЕ ВРЕМЕНИ
-- =========================================================

local success, currentTime = pcall(os.time)

if not success or type(currentTime) ~= "number" then
  writeError("не удалось получить системное время.")
  return 1
end

local dateTable

if utc then
  success, dateTable = pcall(os.date, "!*t", currentTime)
else
  success, dateTable = pcall(os.date, "*t", currentTime)
end

if not success or type(dateTable) ~= "table" then
  writeError("не удалось преобразовать системное время.")
  return 1
end

-- =========================================================
-- ФОРМИРОВАНИЕ ВЫВОДА
-- =========================================================

local format

if customFormat ~= nil then
  format = customFormat
elseif iso then
  format = "%Y-%m-%dT%H:%M:%S"
elseif rfc then
  format = "%a, %d %b %Y %H:%M:%S"
else
  format = "%F %T"
end

-- В OpenComputers используется стандартная библиотека
-- os.date, которая поддерживает UTC через префикс '!'.

if utc then
  format = "!" .. format
end

local formatted, output = pcall(os.date, format, currentTime)

if not formatted or type(output) ~= "string" then
  writeError("не удалось сформировать дату.")
  return 1
end

if rfc then
  output = output .. " GMT"
end

io.write(output, "\n")

return 0
