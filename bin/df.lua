
-- =========================================================
-- pcshopOS: DF — ИСПОЛЬЗОВАНИЕ ФАЙЛОВЫХ СИСТЕМ
-- =========================================================
-- Назначение:
--   Отображение занятого и свободного места на накопителях.
--
-- Использование:
--   df [ПАРАМЕТРЫ] [ПУТИ...]
--
-- Параметры:
--   -h, --human-readable  Человекочитаемый формат.
--       --si              Десятичные единицы (1000).
--       --help            Показать справку.
--       --version         Показать версию.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")
local text = require("text")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  df [ПАРАМЕТРЫ] [ПУТИ...]

Назначение:
  Показывает использование пространства файловых систем.

Параметры:
  -h, --human-readable  Человекочитаемый формат.
      --si              Использовать единицы по 1000.
      --help            Показать справку.
      --version         Показать версию.

Примеры:
  df
  df -h
  df --si -h
  df /home
  df /mnt /home

Столбцы:
  Файловая система  Название накопителя.
  Занято            Используемое пространство.
  Доступно          Свободное пространство.
  Использование     Процент занятого места.
  Точка подключения Путь монтирования.

Примечание:
  Для файловых систем с неограниченным объёмом
  вместо свободного пространства отображается
  значение «не ограничено».
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write("df: ошибка: ", tostring(message), "\n")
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
  io.write("df для pcshopOS, версия ", VERSION, "\n")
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

local humanReadable = takeOption("h", "human-readable")
local si = options.si

options.si = nil

-- Проверка неизвестных параметров.
if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте df --help для справки.\n")
  return 1
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ РАЗМЕРА
-- =========================================================

local function formatSize(size)
  if type(size) ~= "number" then
    return tostring(size or "Н/Д")
  end

  if size ~= size then
    return "Н/Д"
  end

  if size == math.huge then
    return "∞"
  end

  if size == -math.huge then
    return "Н/Д"
  end

  if not humanReadable then
    return string.format("%.0f", size)
  end

  local base = si and 1000 or 1024

  local units

  if si then
    units = {"Б", "кБ", "МБ", "ГБ", "ТБ", "ПБ"}
  else
    units = {"Б", "КиБ", "МиБ", "ГиБ", "ТиБ", "ПиБ"}
  end

  local unit = 1

  while size >= base and unit < #units do
    size = size / base
    unit = unit + 1
  end

  if unit == 1 then
    return string.format("%.0f %s", size, units[unit])
  end

  return string.format("%.1f %s", size, units[unit])
end

-- =========================================================
-- БЕЗОПАСНОЕ ПОЛУЧЕНИЕ ДАННЫХ НАКОПИТЕЛЯ
-- =========================================================

local function safeCall(callback)
  if type(callback) ~= "function" then
    return nil, false
  end

  local success, result = pcall(callback)

  if not success then
    return nil, false
  end

  return result, true
end

local function getSpaceInfo(proxy)
  local used, usedSuccess = safeCall(function()
    return proxy.spaceUsed()
  end)

  local total, totalSuccess = safeCall(function()
    return proxy.spaceTotal()
  end)

  if not usedSuccess or not totalSuccess then
    return nil, nil, nil, nil, false
  end

  -- Проверка неограниченного пространства.
  if total == math.huge then
    return used, "не ограничено", "Н/Д", true, true
  end

  if type(total) ~= "number" or type(used) ~= "number" then
    return used, nil, "Н/Д", nil, false
  end

  if total ~= total or used ~= used or total < 0 or used < 0 then
    return nil, nil, "Н/Д", nil, false
  end

  local available = math.max(total - used, 0)
  local percent

  if total == 0 then
    percent = "Н/Д"
  else
    percent = tostring(math.ceil(used / total * 100)) .. "%"
  end

  return used, available, percent, true, true
end

-- =========================================================
-- ПОЛУЧЕНИЕ ИМЕНИ НАКОПИТЕЛЯ
-- =========================================================

local function getLabel(proxy)
  local label = safeCall(function()
    return proxy.getLabel()
  end)

  if type(label) == "string" and label ~= "" then
    return label
  end

  local address = proxy.address

  if type(address) == "string" then
    return address:sub(1, 8)
  end

  return "Неизвестный накопитель"
end

-- =========================================================
-- СБОР ФАЙЛОВЫХ СИСТЕМ
-- =========================================================

local mounts = {}
local overallError = false

if #args == 0 then
  -- Получение всех подключённых файловых систем.
  local success, reason = pcall(function()
    for proxy, path in fs.mounts() do
      if proxy and type(path) == "string" then
        local previous = mounts[proxy]

        -- Для одного накопителя выбираем кратчайший путь.
        if not previous or #path < #previous then
          mounts[proxy] = path
        end
      end
    end
  end)

  if not success then
    writeError("не удалось получить список накопителей: " .. tostring(reason))
    return 1
  end
else
  -- Получение указанных файловых систем.
  for _, argument in ipairs(args) do
    local resolved = shell.resolve(argument)

    local success, proxy, path = pcall(fs.get, resolved)

    if not success or not proxy then
      writeError("не удалось найти файловую систему: " .. argument)
      overallError = true
    elseif type(path) ~= "string" then
      writeError("не удалось определить точку подключения: " .. argument)
      overallError = true
    else
      mounts[proxy] = path
    end
  end
end

-- =========================================================
-- ПОДГОТОВКА ТАБЛИЦЫ
-- =========================================================

local result = {
  {
    "Файловая система",
    "Занято",
    "Доступно",
    "Использование",
    "Точка подключения"
  }
}

for proxy, path in pairs(mounts) do
  local label = getLabel(proxy)

  local used, available, percent, _, success =
    getSpaceInfo(proxy)

  if not success then
    writeError("не удалось получить информацию о накопителе: " .. label)
    overallError = true
  end

  result[#result + 1] = {
    label,
    formatSize(used),
    formatSize(available),
    tostring(percent or "Н/Д"),
    path
  }
end

-- =========================================================
-- СОРТИРОВКА
-- =========================================================

table.sort(result, function(a, b)
  if a[1] == "Файловая система" then
    return true
  end

  if b[1] == "Файловая система" then
    return false
  end

  return a[5] < b[5]
end)

-- =========================================================
-- ВЫЧИСЛЕНИЕ ШИРИНЫ СТОЛБЦОВ
-- =========================================================

local widths = {}

local unicode = require("unicode")

local function stringLength(value)
  local success, length = pcall(unicode.len, value)

  if success then
    return length
  end

  return #value
end

for _, row in ipairs(result) do
  for column, value in ipairs(row) do
    local length = stringLength(value)

    widths[column] = math.max(
      widths[column] or 0,
      length
    )
  end
end

-- =========================================================
-- ВЫВОД ТАБЛИЦЫ
-- =========================================================

local function printRow(row)
  for column, value in ipairs(row) do
    local padding = column == #row and 0 or 2

    io.write(
      text.padRight(value, widths[column] + padding)
    )
  end

  io.write("\n")
end

for _, row in ipairs(result) do
  printRow(row)
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

if #result == 1 then
  io.write("Подключённые файловые системы не найдены.\n")
end

if overallError then
  return 1
end

return 0
