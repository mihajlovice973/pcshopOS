
--[[
  pcshopOS
  Системная библиотека многопоточности.

  Возможности:
  - Создание потоков.
  - Запуск и приостановка потоков.
  - Возобновление выполнения.
  - Завершение потоков.
  - Ожидание завершения одного или нескольких потоков.
  - Привязка потоков к процессам.
  - Обработка событий внутри потоков.

  Зависимости:
  pipe, event, process, computer.

  Совместимость: OpenComputers / Lua 5.2
]]

local pipe = require("pipe")
local event = require("event")
local process = require("process")
local computer = require("computer")

local thread = {}
local init_thread

-- =========================================================
-- Ожидание завершения потоков
-- =========================================================

-- Ожидает завершения одного или нескольких потоков.
--
-- threads — список потоков.
-- timeout — время ожидания.
-- all     — ожидать завершения всех потоков.
--
-- При all = false достаточно завершения одного потока.
-- При all = true необходимо завершение всех потоков.
--
-- При превышении времени возвращает nil и ошибку.

local function waitForDeath(threads, timeout, all)
  checkArg(1, threads, "table")
  checkArg(2, timeout, "number", "nil")
  checkArg(3, all, "boolean")

  timeout = timeout or math.huge

  local mortician = {}
  local timed_out = true

  local deadline = computer.uptime() + timeout

  while deadline > computer.uptime() do
    local dying = {}
    local living = false

    for _, t in ipairs(threads) do
      local mt = getmetatable(t)
      local result = mt.attached.data.result

      local proc_ok = type(result) ~= "table" or result[1]

      -- Приостановленный поток считается завершенным
      -- для целей ожидания.
      local ready_to_die =
        t:status() ~= "running"
        or not proc_ok

      if ready_to_die then
        dying[#dying + 1] = t
        mortician[t] = true
      else
        living = true
      end
    end

    if (all and not living) or (not all and #dying > 0) then
      timed_out = false
      break
    end

    -- Ожидаем событие до следующего пробуждения.
    -- Потоки, ожидающие события, смогут продолжить работу.
    event.pull(deadline - computer.uptime())
  end

  -- Завершаем потоки, которые уже завершились
  -- или были признаны готовыми к завершению.
  for t in pairs(mortician) do
    t:kill()
  end

  if timed_out then
    return nil, "время ожидания завершения потоков истекло"
  end

  return true
end

-- Ожидание любого одного потока.
function thread.waitForAny(threads, timeout)
  return waitForDeath(threads, timeout, false)
end

-- Ожидание всех потоков.
function thread.waitForAll(threads, timeout)
  return waitForDeath(threads, timeout, true)
end

-- =========================================================
-- Методы объекта потока
-- =========================================================

local box_thread = {}

-- Возобновление приостановленного потока.
function box_thread:resume()
  local mt = getmetatable(self)

  if mt.__status ~= "suspended" then
    return nil, "невозможно возобновить поток: " .. mt.__status
  end

  mt.__status = "running"

  -- Регистрируем пробуждение потока,
  -- если его корневая корутина приостановлена.
  if coroutine.status(self.pco.root) == "suspended"
    and not mt.reg then

    mt.register(0)
  end

  return true
end

-- Приостановка выполняющегося потока.
function box_thread:suspend()
  local mt = getmetatable(self)

  if mt.__status ~= "running" then
    return nil, "невозможно приостановить поток: " .. mt.__status
  end

  mt.__status = "suspended"

  local pco_status = coroutine.status(self.pco.root)

  if pco_status == "running" or pco_status == "normal" then
    mt.coma()
  end

  return true
end

-- Получение состояния потока.
function box_thread:status()
  return getmetatable(self).__status
end

-- Ожидание завершения текущего потока.
function box_thread:join(timeout)
  return waitForDeath({self}, timeout, true)
end

-- Завершение потока.
function box_thread:kill()
  getmetatable(self).close()
end

-- Отвязка от текущего процесса и привязка
-- к начальному системному процессу.
function box_thread:detach()
  return self:attach(init_thread)
end

-- Привязка потока к процессу.
function box_thread:attach(parent)
  local proc = process.info(parent)

  local mt = assert(
    getmetatable(self),
    "ошибка потока: отсутствуют метаданные"
  )

  if not proc then
    return nil, "не удалось привязать поток: процесс не найден"
  end

  if mt.attached == proc then
    return self
  end

  -- Удаляем поток из предыдущего процесса.
  local waiting_handler

  if mt.attached then
    -- Снимаем регистрацию ожидания событий
    -- перед переносом в другой процесс.
    waiting_handler = mt.unregister()

    process.removeHandle(self, mt.attached)
  end

  -- Заменяем close методом ожидания завершения.
  self.close = self.join

  -- Привязываем поток к новому процессу.
  mt.attached = proc

  process.addHandle(self, proc)

  -- Восстанавливаем регистрацию ожидания,
  -- если поток ожидал событие.
  if waiting_handler then
    mt.register(
      waiting_handler.timeout - computer.uptime()
    )
  end

  return self
end

-- Получение текущего потока.
function thread.current()
  local proc = process.findProcess()
  local thread_root

  while proc do
    if thread_root then
      for _, handle in ipairs(proc.data.handles) do
        if handle.pco and handle.pco.root == thread_root then
          return handle
        end
      end
    else
      thread_root = proc.data.coroutine_handler.root
    end

    proc = proc.parent
  end
end

-- =========================================================
-- Создание нового потока
-- =========================================================

function thread.create(fp, ...)
  checkArg(1, fp, "function")

  local mt = {
    __status = "suspended",
    __index = box_thread
  }

  local t = setmetatable({}, mt)

  -- Создаем стек корутин.
  t.pco = pipe.createCoroutineStack(function(...)
    mt.__status = "running"

    local fp_co = t.pco.create(fp)

    -- Выполняем пользовательскую корутину
    -- до ее окончательного завершения.
    --
    -- Вызовы pullSignal передают управление
    -- обратно системному планировщику.
    local args = table.pack(...)

    while true do
      local result = table.pack(
        t.pco.resume(
          fp_co,
          table.unpack(args, 1, args.n)
        )
      )

      if t.pco.status(fp_co) == "dead" then
        -- Обработка ошибок аналогична process.lua.
        if not result[1] then
          local exit_code
          local msg = result[2]

          -- Ошибка может быть строкой
          -- или специальным объектом.
          local reason = "аварийное завершение"

          if type(msg) == "table" then
            if type(msg.reason) == "string" then
              reason = msg.reason
            end

            exit_code = tonumber(msg.code)

          elseif type(msg) == "string" then
            reason = msg
          end

          if not exit_code then
            pcall(
              event.onError,
              string.format("[поток] %s", reason)
            )

            exit_code = 1
          end

          os.exit(exit_code)
        end

        break
      end

      -- Ожидаем следующее событие.
      args = table.pack(
        event.pull(
          table.unpack(result, 2, result.n)
        )
      )
    end
  end, nil, "thread")

  -- =======================================================
  -- Внутреннее управление выполнением потока
  -- =======================================================

  -- Специальное возобновление потока,
  -- позволяющее отслеживать завершение процесса.
  function mt.private_resume(...)
    mt.unregister()

    -- Поток мог быть завершен.
    if t:status() == "dead" then
      return
    end

    local result = table.pack(
      t.pco.resume(t.pco.root, ...)
    )

    -- Если корневая корутина завершилась,
    -- закрываем поток.
    if t.pco.status(t.pco.root) == "dead" then
      mt.close()
    end

    return table.unpack(result, 1, result.n)
  end

  -- Получаем информацию о процессе.
  mt.process = process.list[t.pco.root]

  mt.process.data.handlers = {}

  -- Регистрация обработчика пробуждения.
  function mt.register(timeout)
    mt.id = event.register(
      nil,
      mt.private_resume,
      timeout,
      1,
      mt.attached.data.handlers
    )

    mt.reg = mt.attached.data.handlers[mt.id]
  end

  -- Отмена регистрации обработчика.
  function mt.unregister()
    local id = mt.id
    local reg = mt.reg

    mt.id = nil
    mt.reg = nil

    -- Удаляем обработчик только в том случае,
    -- если он все еще принадлежит этому потоку.
    if id and mt.attached.data.handlers[id] == reg then
      mt.attached.data.handlers[id] = nil

      return reg
    end
  end

  -- Перевод потока в состояние ожидания.
  function mt.coma()
    mt.unregister()

    -- Ожидаем возобновления.
    while mt.__status == "suspended" do
      t.pco.yield_past(t.pco.root, 0)
    end
  end

  -- =======================================================
  -- Перехват ожидания событий процессом
  -- =======================================================

  function mt.process.data.pull(_, timeout)
    -- yield_past передает управление за пределы потока.
    --
    -- Регистрация обработчика позволяет планировщику
    -- автоматически возобновить поток при событии.
    --
    -- Регистрация выполняется в нескольких ситуациях:
    --
    -- 1. При computer.pullSignal.
    -- 2. При переносе потока в другой процесс.
    -- 3. При возобновлении приостановленного потока.
    --
    -- При приостановке поток снимает регистрацию
    -- и ожидает повторного запуска.

    mt.register(timeout)

    local event_data = table.pack(
      t.pco.yield_past(t.pco.root, timeout)
    )

    mt.coma()

    return table.unpack(
      event_data,
      1,
      event_data.n
    )
  end

  -- Закрытие потока.
  function mt.close()
    local old_status = t:status()

    mt.__status = "dead"

    process.removeHandle(t, mt.attached)

    if old_status ~= "dead" then
      event.push("thread_exit")
    end
  end

  -- Привязываем поток к текущему процессу.
  t:attach()

  -- Запускаем поток.
  mt.private_resume(...)

  return t
end

-- =========================================================
-- Инициализация многопоточности
-- =========================================================

do
  local handlers = event.handlers
  local handlers_mt = getmetatable(handlers)

  -- Библиотека событий уже может быть настроена
  -- для многопоточной работы.
  if not handlers_mt.threaded then
    local root_data

    -- Ищем начальный системный процесс.
    for t, p in pairs(process.list) do
      if not p.parent then
        init_thread = t
        root_data = p.data
        break
      end
    end

    assert(
      init_thread,
      "ошибка библиотеки потоков: начальный процесс не найден"
    )

    handlers_mt.threaded = true

    -- Разделяем обработчики корневого процесса
    -- и обработчики отдельных потоков.
    --
    -- Это необходимо для предотвращения
    -- повторной обработки одних и тех же событий.

    root_data.handlers = {}

    -- Сохраняем оригинальную функцию ожидания событий.
    root_data.pull = handlers_mt.__call

    -- Переносим существующие обработчики
    -- в корневой процесс.
    while true do
      local key, value = next(handlers)

      if not key then
        break
      end

      root_data.handlers[key] = value
      handlers[key] = nil
    end

    -- Получение обработчиков текущего процесса.
    handlers_mt.__index = function(_, key)
      return process.info().data.handlers[key]
    end

    -- Добавление и изменение обработчиков.
    handlers_mt.__newindex = function(_, key, value)
      process.info().data.handlers[key] = value
    end

    -- Перебор обработчиков текущего процесса.
    handlers_mt.__pairs = function(_, ...)
      return pairs(process.info().data.handlers, ...)
    end

    -- Перехват ожидания событий.
    handlers_mt.__call = function(tbl, ...)
      return process.info().data.pull(tbl, ...)
    end
  end
end

return thread
