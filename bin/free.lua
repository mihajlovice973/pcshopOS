
-- =========================================================
-- pcshopOS: FREE — ИНФОРМАЦИЯ ОБ ИСПОЛЬЗОВАНИИ ПАМЯТИ
-- =========================================================
-- Назначение:
--   Показывает объём оперативной памяти компьютера.
--
-- Использование:
--   free [параметры]
--
-- Параметры:
--   -h, --help       Показать справку.
--   -b, --bytes      Выводить значения в байтах.
--   -k, --kilobytes  Выводить значения в килобайтах.
--   -m, --megabytes  Выводить значения в мегабайтах.
--   -g, --gigabytes  Выводить значения в гигабайтах.
--   -t, --total      Показывать итоговую строку.
--   -s, --summary    Краткий вывод.
--   --version        Показать версию.
--
-- =========================================================

local computer = require("computer")
local shell = require("shell")

local VERSION = "1.1.0"
local DEFAULT_UNIT = "m"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("free: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  free [параметры]

Назначение:
  Показывает использование оперативной памяти.

Параметры:
  -h, --help       Показать справку.
  -b, --bytes      Выводить значения в байтах.
  -k, --kilobytes  Выводить значения в килобайтах.
  -m, --megabytes  Выводить значения в мегабайтах.
  -g, --gigabytes  Выводить значения в гигабайтах.
  -t, --total      Показывать итоговую строку.
  -s, --summary    Краткий вывод.
  --version        Показать версию.

Примеры:
  free
  free -b
  free -m
  free -g
  free --summary
]])
end

local function formatNumber(value)
  return string.format("%.2f", value)
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

local function pop(...)
  local result

  for i = 1, select("#", ...) do
    local key = select(i, ...)

    if options[key] ~= nil then
      result = options[key]
      options[key] = nil
    end
  end

  return result
end

local help = pop("h", "help")
local version = pop("version")

local bytes = pop("b", "bytes")
local kilobytes = pop("k", "kilobytes")
local megabytes = pop("m", "megabytes")
local gigabytes = pop("g", "gigabytes")

local showTotal = pop("t", "total")
local summary = pop("s", "summary")

if help then
  showHelp()
  return 0
end

if version then
  io.write("free для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  writeError("неизвестный параметр: " .. tostring(next(options)))
  io.write("Используйте free --help для просмотра справки.\n")
  return 1
end

if #args > 0 then
  writeError("лишние аргументы: " .. table.concat(args, " "))
  return 1
end

local selectedUnits = 0

if bytes then selectedUnits = selectedUnits + 1 end
if kilobytes then selectedUnits = selectedUnits + 1 end
if megabytes then selectedUnits = selectedUnits + 1 end
if gigabytes then selectedUnits = selectedUnits + 1 end

if selectedUnits > 1 then
  writeError("выберите только одну единицу измерения.")
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ ИНФОРМАЦИИ О ПАМЯТИ
-- =========================================================

local success, total, free = pcall(function()
  local totalMemory = computer.totalMemory()

  if type(totalMemory) ~= "number" or totalMemory < 0 then
    error("компьютер вернул некорректное значение общей памяти")
  end

  local maxFree = computer.freeMemory()

  if type(maxFree) ~= "number" then
    error("не удалось определить свободную память")
  end

  -- Запускаем сборщик мусора.
  -- Берём максимальное значение свободной памяти,
  -- чтобы уменьшить влияние временных объектов.
  for _ = 1, 40 do
    os.sleep(0)

    local currentFree = computer.freeMemory()

    if type(currentFree) == "number" and currentFree > maxFree then
      maxFree = currentFree
    end
  end

  return totalMemory, math.min(maxFree, totalMemory)
end)

if not success then
  writeError(total)
  return 1
end

free = math.max(0, free)

local used = math.max(0, total - free)

-- =========================================================
-- ВЫБОР ЕДИНИЦ ИЗМЕРЕНИЯ
-- =========================================================

local unit = "MiB"
local divisor = 1024 * 1024

if bytes then
  unit = "B"
  divisor = 1
elseif kilobytes then
  unit = "KiB"
  divisor = 1024
elseif gigabytes then
  unit = "GiB"
  divisor = 1024 * 1024 * 1024
elseif megabytes then
  unit = "MiB"
  divisor = 1024 * 1024
else
  -- По умолчанию показываем мегабайты.
  unit = "MiB"
  divisor = 1024 * 1024
end

local function convert(value)
  if divisor == 1 then
    return string.format("%.0f", value)
  end

  return formatNumber(value / divisor)
end

local totalValue = convert(total)
local usedValue = convert(used)
local freeValue = convert(free)

-- =========================================================
-- ВЫВОД РЕЗУЛЬТАТОВ
-- =========================================================

if summary then
  io.write(
    "Память: ",
    usedValue,
    " / ",
    totalValue,
    " ",
    unit,
    " (свободно ",
    freeValue,
    " ",
    unit,
    ")\n"
  )

  return 0
end

io.write("pcshopOS — использование оперативной памяти\n")
io.write("--------------------------------------------\n")

io.write(string.format("%-18s %12s %s\n", "Показатель", "Значение", unit))
io.write("--------------------------------------------\n")

io.write(string.format("%-18s %12s\n", "Всего:", totalValue))
io.write(string.format("%-18s %12s\n", "Используется:", usedValue))
io.write(string.format("%-18s %12s\n", "Свободно:", freeValue))

if showTotal then
  io.write("--------------------------------------------\n")
  io.write(string.format("%-18s %12s\n", "Общая память:", totalValue))
end

io.write("--------------------------------------------\n")

return 0
