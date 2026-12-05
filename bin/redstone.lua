
-- =========================================================
-- pcshopOS: REDSTONE — УПРАВЛЕНИЕ РЕДСТОУНОМ
-- =========================================================
-- Назначение:
--   Чтение и управление сигналами Redstone.
--
-- Возможности:
--   Обычный Redstone.
--   Цветной (Bundled) Redstone.
--   Беспроводной Redstone.
--   Настройка частоты беспроводного сигнала.
--
-- Использование:
--   redstone <сторона> [значение]
--   redstone -b <сторона> <цвет> [значение]
--   redstone -w [значение]
--   redstone -f [частота]
--
-- Совместимость:
--   OpenComputers / OpenOS API / pcshopOS.
-- =========================================================

local colors = require("colors")
local component = require("component")
local shell = require("shell")
local sides = require("sides")

local VERSION = "1.1.0"

-- =========================================================
-- АРГУМЕНТЫ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
pcshopOS — управление Redstone

Использование:
  redstone <сторона> [значение]
  redstone -b <сторона> <цвет> [значение]
  redstone -w [значение]
  redstone -f [частота]

Режимы:
  <сторона> [значение]
      Прочитать или установить обычный Redstone.
      Значение: от 0 до 15 или on/off.

  -b <сторона> <цвет> [значение]
      Прочитать или установить цветной Redstone.
      Значение: от 0 до 255 или on/off.

  -w [значение]
      Прочитать или установить беспроводной выход.
      Значение: on/off, true/false или 1/0.

  -f [частота]
      Прочитать или изменить частоту беспроводного
      Redstone.

Параметры:
  -h, --help
      Показать справку.

  -V, --version
      Показать версию.

Стороны:
  bottom, top, north, south, west, east

Цвета:
  white, orange, magenta, lightblue, yellow,
  lime, pink, gray, silver, cyan, purple,
  blue, brown, green, red, black

Примеры:
  redstone north
  redstone north 15
  redstone south on
  redstone -b north red 255
  redstone -b north blue off
  redstone -w
  redstone -w on
  redstone -f
  redstone -f 123

Примечание:
  Для беспроводного и цветного Redstone
  необходима соответствующая поддержка устройства.
]])
end

if options.help or options.h then
  showHelp()
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.version or options.V then
  io.write("redstone — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local allowedOptions = {
  b = true,
  w = true,
  f = true,
  h = true,
  help = true,
  V = true,
  version = true
}

for option in pairs(options) do
  if not allowedOptions[option] then
    io.stderr:write(
      "redstone: неизвестный параметр: -",
      tostring(option),
      "\n"
    )
    return 1
  end
end

-- Режимы -b, -w и -f взаимоисключающие.
local selectedModes = 0

if options.b then
  selectedModes = selectedModes + 1
end

if options.w then
  selectedModes = selectedModes + 1
end

if options.f then
  selectedModes = selectedModes + 1
end

if selectedModes > 1 then
  io.stderr:write(
    "redstone: нельзя одновременно использовать несколько режимов\n"
  )
  return 1
end

-- =========================================================
-- ПРОВЕРКА REDSTONE-КОМПОНЕНТА
-- =========================================================

if not component.isAvailable("redstone") then
  io.stderr:write(
    "redstone: не обнаружена Redstone-карта или блок ввода-вывода\n"
  )
  return 1
end

local rs = component.redstone

if not rs then
  io.stderr:write(
    "redstone: не удалось получить Redstone-компонент\n"
  )
  return 1
end

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function reportError(message)
  io.stderr:write(
    "redstone: ",
    tostring(message),
    "\n"
  )
end

-- Безопасный вызов метода компонента.
local function callMethod(method, ...)
  if type(method) ~= "function" then
    return false, "метод недоступен"
  end

  local success, result, reason = pcall(
    method,
    ...
  )

  if not success then
    return false, result
  end

  if result == nil and reason ~= nil then
    return false, reason
  end

  return true, result
end

-- =========================================================
-- ОБРАБОТКА ЛОГИЧЕСКИХ ЗНАЧЕНИЙ
-- =========================================================

local function parseBoolean(value)

  value = tostring(value):lower()

  if value == "true"
    or value == "on"
    or value == "yes"
    or value == "да" then

    return true
  end

  if value == "false"
    or value == "off"
    or value == "no"
    or value == "нет" then

    return false
  end

  return nil
end

-- =========================================================
-- ОБЫЧНЫЙ REDSTONE
-- =========================================================

local function parseRedstoneValue(value, maximum)

  local number = tonumber(value)

  if number then

    if number ~= math.floor(number) then
      return nil, "значение должно быть целым числом"
    end

    if number < 0 or number > maximum then
      return nil,
        "значение должно находиться в диапазоне от 0 до " ..
        tostring(maximum)
    end

    return number
  end

  local boolean = parseBoolean(value)

  if boolean ~= nil then
    return boolean and maximum or 0
  end

  return nil, "некорректное значение сигнала"
end

-- =========================================================
-- ПОЛУЧЕНИЕ СТОРОНЫ
-- =========================================================

local function getSide(value)

  if not value then
    return nil, "не указана сторона"
  end

  local side = sides[value:lower()]

  if side == nil then
    return nil, "неизвестная сторона: " .. tostring(value)
  end

  if type(side) == "string" then
    side = sides[side]
  end

  if type(side) ~= "number" then
    return nil, "не удалось определить сторону"
  end

  return side
end

-- =========================================================
-- БЕСПРОВОДНОЙ REDSTONE
-- =========================================================

local function wirelessMode()

  if type(rs.setWirelessOutput) ~= "function"
    or type(rs.getWirelessOutput) ~= "function"
    or type(rs.getWirelessInput) ~= "function" then

    reportError("беспроводной Redstone недоступен")
    return 1
  end

  if #args > 1 then
    reportError("слишком много аргументов для режима -w")
    return 1
  end

  if #args == 1 then

    local value = parseBoolean(args[1])

    if value == nil then
      local number = tonumber(args[1])

      if number then
        value = number > 0
      else
        reportError("некорректное значение беспроводного выхода")
        return 1
      end
    end

    local success, reason = callMethod(
      rs.setWirelessOutput,
      value
    )

    if not success then
      reportError(
        "не удалось изменить беспроводной выход: " ..
        tostring(reason)
      )
      return 1
    end
  end

  local inputSuccess, input = callMethod(
    rs.getWirelessInput
  )

  local outputSuccess, output = callMethod(
    rs.getWirelessOutput
  )

  if not inputSuccess or not outputSuccess then
    reportError("не удалось получить состояние беспроводного Redstone")
    return 1
  end

  io.write("Вход: ", tostring(input), "\n")
  io.write("Выход: ", tostring(output), "\n")

  return 0
end

-- =========================================================
-- ЧАСТОТА БЕСПРОВОДНОГО REDSTONE
-- =========================================================

local function frequencyMode()

  if type(rs.setWirelessFrequency) ~= "function"
    or type(rs.getWirelessFrequency) ~= "function" then

    reportError("настройка частоты беспроводного Redstone недоступна")
    return 1
  end

  if #args > 1 then
    reportError("слишком много аргументов для режима -f")
    return 1
  end

  if #args == 1 then

    local frequency = tonumber(args[1])

    if not frequency
      or frequency ~= math.floor(frequency)
      or frequency < 0 then

      reportError("частота должна быть неотрицательным целым числом")
      return 1
    end

    local success, reason = callMethod(
      rs.setWirelessFrequency,
      frequency
    )

    if not success then
      reportError(
        "не удалось изменить частоту: " ..
        tostring(reason)
      )
      return 1
    end
  end

  local success, frequency = callMethod(
    rs.getWirelessFrequency
  )

  if not success then
    reportError(
      "не удалось получить частоту: " ..
      tostring(frequency)
    )
    return 1
  end

  io.write(
    "Частота: ",
    tostring(frequency),
    "\n"
  )

  return 0
end

-- =========================================================
-- ЦВЕТНОЙ REDSTONE
-- =========================================================

local function bundledMode()

  if type(rs.setBundledOutput) ~= "function"
    or type(rs.getBundledInput) ~= "function"
    or type(rs.getBundledOutput) ~= "function" then

    reportError("цветной Redstone недоступен")
    return 1
  end

  if #args < 2 or #args > 3 then
    reportError(
      "использование: redstone -b <сторона> <цвет> [значение]"
    )
    return 1
  end

  local side, sideError = getSide(args[1])

  if not side then
    reportError(sideError)
    return 1
  end

  local color = colors[args[2]:lower()]

  if color == nil then
    reportError("неизвестный цвет: " .. tostring(args[2]))
    return 1
  end

  if type(color) == "string" then
    color = colors[color]
  end

  if type(color) ~= "number" then
    reportError("не удалось определить цветовой канал")
    return 1
  end

  if #args == 3 then

    local value, valueError = parseRedstoneValue(
      args[3],
      255
    )

    if value == nil then
      reportError(valueError)
      return 1
    end

    local success, reason = callMethod(
      rs.setBundledOutput,
      side,
      color,
      value
    )

    if not success then
      reportError(
        "не удалось установить цветной сигнал: " ..
        tostring(reason)
      )
      return 1
    end
  end

  local inputSuccess, input = callMethod(
    rs.getBundledInput,
    side,
    color
  )

  local outputSuccess, output = callMethod(
    rs.getBundledOutput,
    side,
    color
  )

  if not inputSuccess or not outputSuccess then
    reportError("не удалось прочитать цветной сигнал")
    return 1
  end

  io.write("Вход: ", tostring(input), "\n")
  io.write("Выход: ", tostring(output), "\n")

  return 0
end

-- =========================================================
-- ОБЫЧНЫЙ REDSTONE
-- =========================================================

local function normalMode()

  if #args < 1 or #args > 2 then
    reportError(
      "использование: redstone <сторона> [значение]"
    )
    return 1
  end

  local side, sideError = getSide(args[1])

  if not side then
    reportError(sideError)
    return 1
  end

  if type(rs.getInput) ~= "function"
    or type(rs.getOutput) ~= "function"
    or type(rs.setOutput) ~= "function" then

    reportError("обычный Redstone недоступен")
    return 1
  end

  if #args == 2 then

    local value, valueError = parseRedstoneValue(
      args[2],
      15
    )

    if value == nil then
      reportError(valueError)
      return 1
    end

    local success, reason = callMethod(
      rs.setOutput,
      side,
      value
    )

    if not success then
      reportError(
        "не удалось установить сигнал: " ..
        tostring(reason)
      )
      return 1
    end
  end

  local inputSuccess, input = callMethod(
    rs.getInput,
    side
  )

  local outputSuccess, output = callMethod(
    rs.getOutput,
    side
  )

  if not inputSuccess or not outputSuccess then
    reportError("не удалось прочитать состояние Redstone")
    return 1
  end

  io.write("Вход: ", tostring(input), "\n")
  io.write("Выход: ", tostring(output), "\n")

  return 0
end

-- =========================================================
-- ВЫБОР РЕЖИМА
-- =========================================================

if options.w then
  return wirelessMode()

elseif options.f then
  return frequencyMode()

elseif options.b then
  return bundledMode()

else
  return normalMode()
end

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
