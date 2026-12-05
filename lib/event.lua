
--[[
  pcshopOS — Система событий
  -----------------------------------------------
  Управление системными сигналами, обработчиками,
  таймерами и ожиданием событий.

  Основные функции:
    event.register()      — регистрация обработчика;
    event.listen()        — регистрация постоянного обработчика;
    event.pull()          — ожидание события;
    event.pullFiltered()  — ожидание события с фильтром;
    event.push()          — отправка системного сигнала.

  Дополнительные возможности:
    Обработка Ctrl+C;
    Обработка Ctrl+Alt+C;
    Периодические таймеры;
    Фильтрация сигналов;
    Защита от ошибок обработчиков.

  Зависимости:
    computer
    keyboard
    process
    package

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local computer = require("computer")
local keyboard = require("keyboard")

local event = {}
local handlers = {}

-- Время последнего обнаруженного Ctrl+C.
local lastInterrupt = -math.huge

-- Таблица обработчиков доступна другим библиотекам.
event.handlers = handlers

-------------------------------------------------------------------------------
-- Регистрация обработчика события
-------------------------------------------------------------------------------

-- Регистрирует обработчик системного события.
--
-- Аргументы:
--   key          — имя события или nil для любого события;
--   callback     — функция обработки;
--   interval     — интервал срабатывания;
--   times        — количество срабатываний;
--   opt_handlers — альтернативная таблица обработчиков.
--
-- Возвращает уникальный идентификатор обработчика.
--
-- Если key равен nil, обработчик получает все события.
--
-- Если interval указан, обработчик также может
-- срабатывать по таймеру.

function event.register(key, callback, interval, times, opt_handlers)
  checkArg(2, callback, "function")
  checkArg(3, interval, "number", "nil")
  checkArg(4, times, "number", "nil")
  checkArg(5, opt_handlers, "table", "nil")

  interval = interval or math.huge
  times = times or 1
  opt_handlers = opt_handlers or handlers

  if interval < 0 then
    error("Интервал обработчика не может быть отрицательным", 2)
  end

  if times < 0 then
    error("Количество срабатываний не может быть отрицательным", 2)
  end

  local handler = {
    key = key,
    times = times,
    callback = callback,
    interval = interval
  }

  handler.timeout = computer.uptime() + handler.interval

  -- Ищем свободный идентификатор.
  local id = 0

  repeat
    id = id + 1
  until not opt_handlers[id]

  opt_handlers[id] = handler

  return id
end

-------------------------------------------------------------------------------
-- Получение исходной функции ожидания сигналов
-------------------------------------------------------------------------------

-- Сохраняем оригинальную функцию до её переопределения.
local _pullSignal = computer.pullSignal

-- Таблица обработчиков может использоваться как функция
-- для непосредственного вызова исходного pullSignal.

setmetatable(handlers, {
  __call = function(_, ...)
    return _pullSignal(...)
  end
})

-------------------------------------------------------------------------------
-- Обработка системных событий
-------------------------------------------------------------------------------

-- Перехватываем computer.pullSignal.
--
-- Добавляем:
--   выполнение зарегистрированных обработчиков;
--   поддержку таймеров;
--   обработку Ctrl+C;
--   обработку Ctrl+Alt+C.

computer.pullSignal = function(seconds)
  checkArg(1, seconds, "number", "nil")

  seconds = seconds or math.huge

  local uptime = computer.uptime
  local deadline = uptime() + seconds

  repeat

    ---------------------------------------------------------------------------
    -- Обнаружение Ctrl+C
    ---------------------------------------------------------------------------

    local currentTime = uptime()

    local interrupting =
      currentTime - lastInterrupt > 1
      and keyboard.isControlDown()
      and keyboard.isKeyDown(keyboard.keys.c)

    if interrupting then
      lastInterrupt = currentTime

      if keyboard.isAltDown() then
        -- Ctrl+Alt+C отправляет сигнал прерывания
        -- текущему процессу.
        local process = require("process")
        process.info().data.signal("interrupted", 0)

        return
      end

      -- Обычный Ctrl+C создаёт системное событие.
      event.push("interrupted", lastInterrupt)
    end

    ---------------------------------------------------------------------------
    -- Поиск ближайшего таймера
    ---------------------------------------------------------------------------

    local closest = deadline

    for _, handler in pairs(handlers) do
      closest = math.min(
        handler.timeout,
        closest
      )
    end

    ---------------------------------------------------------------------------
    -- Ожидание следующего события
    ---------------------------------------------------------------------------

    local waitTime = math.max(
      0,
      closest - uptime()
    )

    local event_data = table.pack(
      handlers(waitTime)
    )

    local signal = event_data[1]

    ---------------------------------------------------------------------------
    -- Создание копии таблицы обработчиков
    ---------------------------------------------------------------------------

    -- Обработчики могут изменять таблицу handlers
    -- во время выполнения callback.
    --
    -- Поэтому сначала создаём снимок таблицы.

    local copy = {}

    for id, handler in pairs(handlers) do
      copy[id] = handler
    end

    ---------------------------------------------------------------------------
    -- Выполнение обработчиков
    ---------------------------------------------------------------------------

    for id, handler in pairs(copy) do

      -- Условия срабатывания:
      --   key == nil — любое событие;
      --   key == signal — совпадение события;
      --   timeout — наступление времени таймера.

      if (
        handler.key == nil
        or handler.key == signal
      ) or uptime() >= handler.timeout then

        handler.times = handler.times - 1

        -- Назначаем следующее время срабатывания.
        handler.timeout = handler.timeout + handler.interval

        -----------------------------------------------------------------------
        -- Удаление завершённых обработчиков
        -----------------------------------------------------------------------

        -- Удаляем обработчик до вызова callback.
        -- Это важно, если callback самостоятельно ожидает события.
        --
        -- Дополнительно проверяем, что обработчик
        -- всё ещё находится под тем же идентификатором.

        if handler.times <= 0
          and handlers[id] == handler then

          handlers[id] = nil
        end

        -----------------------------------------------------------------------
        -- Вызов callback
        -----------------------------------------------------------------------

        local result, message = pcall(
          handler.callback,
          table.unpack(
            event_data,
            1,
            event_data.n
          )
        )

        if not result then
          -- Ошибки обработчиков передаются системному
          -- обработчику ошибок, если он доступен.
          if type(event.onError) == "function" then
            pcall(event.onError, message)
          end

        elseif message == false
          and handlers[id] == handler then

          -- Callback может вернуть false,
          -- чтобы отменить дальнейшие срабатывания.
          handlers[id] = nil
        end
      end
    end

    ---------------------------------------------------------------------------
    -- Возврат полученного сигнала
    ---------------------------------------------------------------------------

    if signal then
      return table.unpack(
        event_data,
        1,
        event_data.n
      )
    end

  until uptime() >= deadline
end

-------------------------------------------------------------------------------
-- Создание фильтра событий
-------------------------------------------------------------------------------

-- Создаёт фильтр по имени события и его аргументам.
--
-- name — строковый шаблон имени события.
-- Остальные аргументы сравниваются с аргументами сигнала.
--
-- Если name не указан и дополнительных фильтров нет,
-- возвращается nil.

local function createPlainFilter(name, ...)
  local filter = table.pack(...)

  if name == nil and filter.n == 0 then
    return nil
  end

  return function(...)
    local signal = table.pack(...)

    ---------------------------------------------------------------------------
    -- Проверка имени события
    ---------------------------------------------------------------------------

    if name and not (
      type(signal[1]) == "string"
      and signal[1]:match(name)
    ) then
      return false
    end

    ---------------------------------------------------------------------------
    -- Проверка аргументов события
    ---------------------------------------------------------------------------

    for i = 1, filter.n do
      if filter[i] ~= nil
        and filter[i] ~= signal[i + 1] then

        return false
      end
    end

    return true
  end
end

-------------------------------------------------------------------------------
-- Постоянная регистрация обработчика
-------------------------------------------------------------------------------

-- Регистрирует обработчик, который продолжает работать,
-- пока не будет удалён.
--
-- Возвращает:
--   false — если такой обработчик уже существует;
--   id    — идентификатор нового обработчика.

function event.listen(name, callback)
  checkArg(1, name, "string")
  checkArg(2, callback, "function")

  -- Проверяем наличие такого обработчика.
  for _, handler in pairs(handlers) do
    if handler.key == name
      and handler.callback == callback then

      return false
    end
  end

  return event.register(
    name,
    callback,
    math.huge,
    math.huge
  )
end

-------------------------------------------------------------------------------
-- Ожидание события
-------------------------------------------------------------------------------

-- Ожидает событие с необязательным фильтром.
--
-- Варианты:
--   event.pull()
--   event.pull("key_down")
--   event.pull(5)
--   event.pull(5, "key_down")
--   event.pull("key_down", address)
--
-- Возвращает аргументы полученного сигнала.

function event.pull(...)
  local args = table.pack(...)

  if type(args[1]) == "string" then

    return event.pullFiltered(
      createPlainFilter(...)
    )

  else
    checkArg(1, args[1], "number", "nil")
    checkArg(2, args[2], "string", "nil")

    return event.pullFiltered(
      args[1],
      createPlainFilter(
        select(2, ...)
      )
    )
  end
end

-------------------------------------------------------------------------------
-- Ожидание события с пользовательским фильтром
-------------------------------------------------------------------------------

-- Ожидает событие, удовлетворяющее функции filter.
--
-- Варианты:
--   event.pullFiltered()
--   event.pullFiltered(5)
--   event.pullFiltered(filter)
--   event.pullFiltered(5, filter)
--
-- seconds — время ожидания в секундах;
-- filter  — функция проверки события.
--
-- Если подходящее событие не поступило,
-- функция возвращает nil.

function event.pullFiltered(...)
  local args = table.pack(...)

  local seconds, filter = math.huge

  if type(args[1]) == "function" then
    filter = args[1]

  else
    checkArg(1, args[1], "number", "nil")
    checkArg(2, args[2], "function", "nil")

    seconds = args[1]
    filter = args[2]
  end

  local deadline = computer.uptime()
    + (seconds or math.huge)

  repeat
    local waitTime = deadline - computer.uptime()

    if waitTime < 0 then
      break
    end

    local signal = table.pack(
      computer.pullSignal(waitTime)
    )

    if signal.n > 0 then
      if not (seconds or filter)
        or filter == nil
        or filter(
          table.unpack(
            signal,
            1,
            signal.n
          )
        ) then

        return table.unpack(
          signal,
          1,
          signal.n
        )
      end
    end

  until signal.n == 0
end

-------------------------------------------------------------------------------
-- Отправка системного сигнала
-------------------------------------------------------------------------------

-- Позволяет отправлять сигналы другим обработчикам.
--
-- Пример:
--   event.push("pcshop_message", "Привет")

event.push = computer.pushSignal

-------------------------------------------------------------------------------
-- Загрузка расширенной библиотеки событий
-------------------------------------------------------------------------------

-- Дополнительные функции загружаются отложенно.
-- Это сохраняет быструю загрузку основной библиотеки.

require("package").delay(
  event,
  "/lib/core/full_event.lua"
)

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return event
