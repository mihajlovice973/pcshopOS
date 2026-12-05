
-- =========================================================
-- pcshopOS: SLEEP — ПРИОСТАНОВКА ВЫПОЛНЕНИЯ
-- =========================================================
-- Назначение:
--   Приостанавливает выполнение программы на заданное время.
--
-- Использование:
--   sleep ЧИСЛО[СУФФИКС]...
--
-- Суффиксы:
--   s — секунды (по умолчанию).
--   m — минуты.
--   h — часы.
--   d — дни.
--
-- Особенности:
--   Поддерживаются дробные значения времени.
--   Несколько аргументов суммируются.
--   Ожидание можно прервать событием interrupted.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local shell = require("shell")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.help or options.h then
  io.write([[
Использование: sleep ЧИСЛО[СУФФИКС]...

Назначение:
  Приостанавливает выполнение программы на заданное время.

Суффиксы:
  s  секунды (по умолчанию).
  m  минуты.
  h  часы.
  d  дни.

Параметры:
  -h, --help     Показать справку.
  -V, --version  Показать версию.

Примеры:
  sleep 5
  sleep 0.5
  sleep 10s
  sleep 2m
  sleep 1h
  sleep 1d
  sleep 1h 30m
  sleep 30s 500ms

Примечание:
  Поддерживаются дробные значения.
  Несколько интервалов суммируются.
  Ожидание может быть прервано событием interrupted.
]])
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("sleep — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local function showError(argument)
  io.stderr:write(
    "sleep: неверный параметр: ",
    tostring(argument),
    "\n"
  )

  io.stderr:write(
    "Используйте 'sleep --help' для получения справки.\n"
  )
end

local unknownOption = next(options)

if unknownOption then
  showError("-" .. tostring(unknownOption))
  return 1
end

if #args == 0 then
  io.stderr:write(
    "sleep: необходимо указать время ожидания\n"
  )

  io.stderr:write(
    "Используйте 'sleep --help' для получения справки.\n"
  )

  return 1
end

-- =========================================================
-- МНОЖИТЕЛИ ВРЕМЕНИ
-- =========================================================

local timeMultipliers = {
  s = 1,
  m = 60,
  h = 60 * 60,
  d = 60 * 60 * 24
}

-- =========================================================
-- РАЗБОР ИНТЕРВАЛОВ
-- =========================================================

local totalTime = 0

for _, value in ipairs(args) do

  if type(value) ~= "string" then
    showError(value)
    return 1
  end

  -- Разрешённые форматы:
  -- 10
  -- 10s
  -- 0.5
  -- .5m
  -- 1.25h

  local numberPart, timeType = value:match(
    "^((%d+%.?%d*)|(%.%d+))([smhd]?)$"
  )

  -- Lua patterns не поддерживают альтернативы через |.
  -- Поэтому используем дополнительный разбор.
  if not numberPart then
    local numeric, suffix = value:match(
      "^([%d%.]+)([smhd]?)$"
    )

    if numeric then
      numberPart = numeric
      timeType = suffix
    end
  end

  local interval = tonumber(numberPart)

  if not interval
    or interval ~= interval
    or interval < 0
    or interval == math.huge then

    showError(value)
    return 1
  end

  local multiplier = timeMultipliers[timeType or ""]

  if not multiplier then
    showError(value)
    return 1
  end

  local duration = interval * multiplier

  if duration == math.huge then
    showError(value)
    return 1
  end

  totalTime = totalTime + duration

  if totalTime == math.huge then
    showError(value)
    return 1
  end
end

-- =========================================================
-- ПОЛУЧЕНИЕ ПОТОКА ВВОДА
-- =========================================================

local stream = io.stdin and io.stdin.stream

if not stream then
  io.stderr:write(
    "sleep: поток стандартного ввода недоступен\n"
  )

  return 1
end

-- =========================================================
-- ВЫБОР МЕХАНИЗМА ОЖИДАНИЯ
-- =========================================================

local pull = stream.pull

if type(pull) == "function" then

  -- Используем встроенный механизм ожидания потока.
  local success, reason = pcall(
    pull,
    stream,
    totalTime,
    "interrupted"
  )

  if not success then
    io.stderr:write(
      "sleep: ошибка ожидания: ",
      tostring(reason),
      "\n"
    )

    return 1
  end

else

  -- Резервный механизм через библиотеку event.
  local eventSuccess, event = pcall(
    require,
    "event"
  )

  if not eventSuccess
    or type(event) ~= "table"
    or type(event.pull) ~= "function" then

    io.stderr:write(
      "sleep: механизм ожидания событий недоступен\n"
    )

    return 1
  end

  local success, reason = pcall(
    event.pull,
    totalTime,
    "interrupted"
  )

  if not success then
    io.stderr:write(
      "sleep: ошибка ожидания: ",
      tostring(reason),
      "\n"
    )

    return 1
  end
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
