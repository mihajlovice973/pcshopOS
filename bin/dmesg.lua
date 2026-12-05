
-- =========================================================
-- pcshopOS: DMESG — МОНИТОР СИСТЕМНЫХ СОБЫТИЙ
-- =========================================================
-- Назначение:
--   Отображение событий OpenComputers в реальном времени.
--
-- Использование:
--   dmesg [параметры] [фильтры событий...]
--
-- Параметры:
--   -n N          Показать N событий и завершить работу.
--   -t            Не показывать временные метки.
--   -q            Отключить цветной вывод.
--   --help        Показать справку.
--   --version     Показать версию.
--
-- Примеры:
--   dmesg
--   dmesg component_added
--   dmesg component_added component_removed
--   dmesg -n 20
--   dmesg -q
--
-- Для завершения нажмите Ctrl+C.
--
-- =========================================================

local event = require("event")
local tty = require("tty")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
Использование:
  dmesg [ПАРАМЕТРЫ] [ФИЛЬТРЫ СОБЫТИЙ...]

Назначение:
  Отображает системные события OpenComputers в реальном времени.

Параметры:
  -n N          Завершить работу после N событий.
  -t            Отключить временные метки.
  -q            Отключить цветное оформление.
  --help        Показать эту справку.
  --version     Показать версию.

Фильтры:
  Можно указать названия событий, которые нужно отслеживать.

Примеры:
  dmesg
  dmesg component_added
  dmesg component_added component_removed
  dmesg -n 20
  dmesg -t
  dmesg -q

Управление:
  Ctrl+C — завершить мониторинг.

Примечание:
  Команда отображает поток событий OpenComputers,
  а не читает журнал загрузки или отдельный системный лог.
]])
end

local function writeError(message)
  io.stderr:write("dmesg: ошибка: ", tostring(message), "\n")
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = require("shell").parse(...)

if not args or not options then
  writeError("не удалось разобрать параметры.")
  return 1
end

if options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("dmesg для pcshopOS, версия ", VERSION, "\n")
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

local limit = takeOption("n", "count")
local noTimestamp = takeOption("t", "no-time")
local noColor = takeOption("q", "quiet")

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: --" .. tostring(key))
  end

  return 1
end

-- =========================================================
-- ПРОВЕРКА ОГРАНИЧЕНИЯ
-- =========================================================

if limit ~= nil then
  limit = tonumber(limit)

  if not limit or limit < 1 or limit ~= math.floor(limit) then
    writeError("параметр -n должен быть положительным целым числом.")
    return 1
  end
end

-- =========================================================
-- ФИЛЬТРЫ СОБЫТИЙ
-- =========================================================

local filters = {}

for _, name in ipairs(args) do
  if type(name) ~= "string" or name == "" then
    writeError("недопустимое имя события.")
    return 1
  end

  filters[#filters + 1] = name
end

-- =========================================================
-- ПОДГОТОВКА ТЕРМИНАЛА
-- =========================================================

local gpu = tty.gpu()
local interactive = io.output().tty == true

local oldForeground
local oldPalette

local useColor = interactive and not noColor and gpu ~= nil

if useColor then
  local success, foreground, palette = pcall(gpu.getForeground)

  if success then
    oldForeground = foreground
    oldPalette = palette
  else
    useColor = false
  end
end

local COLORS = {
  time = 0xCC2200,
  event = 0x44CC00,
  data = 0xB0B00F,
  normal = 0xFFFFFF,
  interrupted = 0xFF5555
}

local function setColor(color)
  if useColor then
    pcall(gpu.setForeground, color)
  end
end

local function restoreColor()
  if useColor and oldForeground ~= nil then
    pcall(gpu.setForeground, oldForeground, oldPalette)
  end
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ СОБЫТИЯ
-- =========================================================

local function formatEvent(values, count)
  local eventName = tostring(values[1] or "неизвестно")

  if not noTimestamp then
    setColor(COLORS.time)
    io.write("[", os.date("%H:%M:%S"), "] ")
  end

  setColor(COLORS.event)

  io.write(
    eventName,
    string.rep(" ", math.max(11 - #eventName, 1))
  )

  setColor(COLORS.data)

  local source = tostring(values[2] or "")

  io.write(
    source,
    string.rep(" ", math.max(37 - #source, 1))
  )

  setColor(COLORS.normal)

  for i = 3, count do
    io.write("  ", tostring(values[i]))
  end

  io.write("\n")
end

-- =========================================================
-- ПОЛУЧЕНИЕ СОБЫТИЙ
-- =========================================================

local function pullEvent()
  if #filters > 0 then
    return table.pack(
      event.pullMultiple("interrupted", table.unpack(filters))
    )
  end

  return table.pack(event.pull())
end

-- =========================================================
-- МОНИТОРИНГ
-- =========================================================

local received = 0
local interrupted = false
local runtimeError

io.write("Мониторинг событий pcshopOS. Нажмите Ctrl+C для выхода.\n")

local success, reason = pcall(function()
  while true do
    local values = pullEvent()

    if values[1] == "interrupted" then
      interrupted = true
      break
    end

    if values[1] ~= nil then
      formatEvent(values, values.n)
      received = received + 1
    end

    if limit and received >= limit then
      break
    end
  end
end)

if not success then
  runtimeError = reason
end

-- =========================================================
-- ВОССТАНОВЛЕНИЕ ТЕРМИНАЛА
-- =========================================================

restoreColor()

if runtimeError then
  writeError(runtimeError)
  return 1
end

if interrupted then
  io.write("\nМониторинг остановлен.\n")
end

if limit and received >= limit then
  io.write("Достигнут лимит событий: ", tostring(received), "\n")
end

return 0
