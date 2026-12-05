
local event = require("event")

-- =========================================================
-- Создание фильтра для нескольких типов событий
-- =========================================================

local function createMultipleFilter(...)
  local filters = table.pack(...)

  if filters.n == 0 then
    return nil
  end

  -- Проверяем типы фильтров заранее.
  for i = 1, filters.n do
    if filters[i] ~= nil and type(filters[i]) ~= "string" then
      error("фильтр события должен быть строкой или nil", 3)
    end
  end

  return function(...)
    local signal = table.pack(...)

    if type(signal[1]) ~= "string" then
      return false
    end

    for i = 1, filters.n do
      local filter = filters[i]

      if filter ~= nil then
        local ok, matched = pcall(
          string.match,
          signal[1],
          filter
        )

        if ok and matched then
          return true
        end
      end
    end

    return false
  end
end

-- =========================================================
-- Ожидание нескольких типов событий
-- =========================================================

function event.pullMultiple(...)
  local seconds
  local args

  if type((...)) == "number" then
    seconds = select(1, ...)
    args = table.pack(select(2, ...))

    for i = 1, args.n do
      checkArg(i + 1, args[i], "string", "nil")
    end
  else
    args = table.pack(...)

    for i = 1, args.n do
      checkArg(i, args[i], "string", "nil")
    end
  end

  local filter = createMultipleFilter(
    table.unpack(args, 1, args.n)
  )

  return event.pullFiltered(seconds, filter)
end

-- =========================================================
-- Отмена таймера или обработчика
-- =========================================================

function event.cancel(timerId)
  checkArg(1, timerId, "number")

  if event.handlers[timerId] then
    event.handlers[timerId] = nil
    return true
  end

  return false
end

-- =========================================================
-- Удаление обработчика события
-- =========================================================

function event.ignore(name, callback)
  checkArg(1, name, "string")
  checkArg(2, callback, "function")

  for id, handler in pairs(event.handlers) do
    if handler.key == name and handler.callback == callback then
      event.handlers[id] = nil
      return true
    end
  end

  return false
end

-- =========================================================
-- Журналирование ошибок
-- =========================================================

function event.onError(message)
  local log, reason = io.open("/tmp/event.log", "a")

  if not log then
    return nil, reason
  end

  local success, writeReason = pcall(
    log.write,
    log,
    tostring(message),
    "\n"
  )

  local closeSuccess, closeReason = pcall(
    log.close,
    log
  )

  if not success then
    return nil, writeReason
  end

  if not closeSuccess then
    return nil, closeReason
  end

  return true
end

-- =========================================================
-- Регистрация таймера
-- =========================================================

function event.timer(interval, callback, times)
  checkArg(1, interval, "number")
  checkArg(2, callback, "function")
  checkArg(3, times, "number", "nil")

  if interval <= 0 then
    error("интервал таймера должен быть больше нуля", 2)
  end

  if times ~= nil and times < 0 then
    error("количество повторений не может быть отрицательным", 2)
  end

  return event.register(false, callback, interval, times)
end
