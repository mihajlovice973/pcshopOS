
local process = {}

-- =========================================================
-- Реестр процессов
-- =========================================================

-- Таблица зарегистрированных процессов.
--
-- Слабые ключи позволяют Lua автоматически удалять
-- записи, если корутины больше нигде не используются.

process.list = setmetatable({}, {
  __mode = "k"
})

-- =========================================================
-- Поиск процесса
-- =========================================================

-- Находит процесс по корутине.
--
-- Если корутина не передана, используется текущая.
--
-- Учитываются:
-- - основные корутины процессов;
-- - дополнительные экземпляры процессов.

function process.findProcess(co)
  co = co or coroutine.running()

  for main, p in pairs(process.list) do

    if main == co then
      return p
    end

    for _, instance in pairs(p.instances or {}) do
      if instance == co then
        return p
      end
    end
  end
end

-- =========================================================
-- Загрузка процесса
-- =========================================================

-- Создаёт новый процесс.
--
-- path:
--   Путь к программе или функция Lua.
--
-- env:
--   Окружение программы. Если не передано,
--   используется окружение родительского процесса.
--
-- init:
--   Функция первоначальной подготовки аргументов.
--
-- name:
--   Имя процесса.
--
-- Возвращает:
--   coroutine — созданная корутина;
--   nil, reason — ошибка создания.

function process.load(path, env, init, name)
  checkArg(1, path, "string", "function")
  checkArg(2, env, "table", "nil")
  checkArg(3, init, "function", "nil")
  checkArg(4, name, "string", "nil")

  assert(
    type(path) == "string" or env == nil,
    "process cannot load function environments"
  )

  -- Определяем родительский процесс.
  local p = process.findProcess()

  -- Сохраняем исходную модель наследования окружения.
  env = env or p.env

  local code

  if type(path) == "string" then

    -- Загрузка программы по пути.
    code = function(...)

      local fs = require("filesystem")
      local shell = require("shell")

      -- Разрешаем путь к исполняемому файлу.
      local program, reason = shell.resolve(path, "lua")

      if not program then
        return require("tools/programLocations").reportNotFound(
          path,
          reason
        )
      end

      -- Сохраняем путь текущей программы.
      os.setenv("_", program)

      -- Проверяем наличие shebang.
      local f = fs.open(program)

      if f then
        local shebang = (f:read(1024) or ""):match("^#!([^\n]+)")
        f:close()

        if shebang then
          path = shebang:gsub("%s", "")
          return code(program, ...)
        end
      end

      -- Загружаем Lua-программу.
      return assert(
        loadfile(program, "bt", env)
      )(...)
    end

  else

    -- Если передана функция, используем её напрямую.
    code = path
  end

  -- =======================================================
  -- Создание корутины
  -- =======================================================

  local thread

  thread = coroutine.create(function(...)

    -- Используем xpcall, чтобы гарантировать
    -- очистку процесса после завершения программы.

    local result = {
      xpcall(
        function(...)

          init = init or function(...)
            return ...
          end

          return code(init(...))
        end,

        function(msg)

          -- Штатное завершение процесса.
          if type(msg) == "table" and msg.reason == "terminated" then
            return msg.code or 0
          end

          -- Сохраняем ошибку и трассировку.
          return {
            msg,
            debug.traceback()
          }
        end,

        ...
      )
    }

    -- =====================================================
    -- Обработка исключений
    -- =====================================================

    if not result[1] and type(result[2]) == "table" then

      -- Выводим информацию об ошибке.
      xpcall(
        function()

          local stack = result[2][2]:gsub(
            "^([^\n]*\n)[^\n]*\n[^\n]*\n",
            "%1"
          )

          io.stderr:write(
            string.format(
              "%s:\n%s",
              result[2][1] or "",
              stack
            )
          )
        end,

        function(msg)

          io.stderr:write(
            "process library exception handler crashed: ",
            tostring(msg)
          )
        end
      )

      result[2] = 128
    end

    -- =====================================================
    -- Завершение процесса
    -- =====================================================

    -- Сначала закрываем процесс, поскольку обработчик
    -- завершения может открыть файлы или другие ресурсы.
    process.internal.close(thread, result)

    return select(
      2,
      table.unpack(result)
    )
  end)

  -- =======================================================
  -- Информация о новом процессе
  -- =======================================================

  local new_proc = {
    path = path,
    command = name or tostring(path),
    env = env,

    data = {
      handles = {},
      io = {}
    },

    parent = p,

    instances = setmetatable({}, {
      __mode = "v"
    })
  }

  -- Копируем файловые дескрипторы родительского процесса.
  for i, fd in pairs(p.data.io) do
    new_proc.data.io[i] = io.dup(fd)
  end

  -- Остальные данные наследуются от родительского процесса.
  setmetatable(new_proc.data, {
    __index = p.data
  })

  -- Регистрируем новую корутину.
  process.list[thread] = new_proc

  return thread
end

-- =========================================================
-- Информация о процессе
-- =========================================================

-- Возвращает информацию о процессе.
--
-- levelOrThread:
--   thread — конкретная корутина;
--   number — уровень родительского процесса;
--   nil    — текущий процесс.
--
-- Возвращает таблицу:
--   path
--   env
--   command
--   data

function process.info(levelOrThread)
  checkArg(
    1,
    levelOrThread,
    "thread",
    "number",
    "nil"
  )

  local p

  if type(levelOrThread) == "thread" then

    p = process.findProcess(levelOrThread)

  else

    local level = levelOrThread or 1

    p = process.findProcess()

    while level > 1 and p do
      p = p.parent
      level = level - 1
    end
  end

  if p then
    return {
      path = p.path,
      env = p.env,
      command = p.command,
      data = p.data
    }
  end
end

-- =========================================================
-- Внутренний API
-- =========================================================

-- Внутренние функции управления процессами.
-- API предназначен для системных библиотек.

process.internal = {}

-- =========================================================
-- Закрытие процесса
-- =========================================================

-- Закрывает процесс и освобождает его ресурсы.
--
-- thread:
--   Корутина процесса.
--
-- result:
--   Результат завершения процесса.

function process.internal.close(thread, result)
  checkArg(1, thread, "thread")

  local info = process.info(thread)

  -- Процесс мог быть закрыт ранее.
  if not info then
    return
  end

  local pdata = info.data

  -- Сохраняем результат выполнения.
  pdata.result = result

  -- Закрываем зарегистрированные дескрипторы.
  while pdata.handles[1] do

    local handle = table.remove(
      pdata.handles
    )

    if handle.close then
      pcall(handle.close, handle)
    end
  end

  -- Удаляем процесс из реестра.
  process.list[thread] = nil
end

-- =========================================================
-- Продолжение выполнения корутины
-- =========================================================

-- Выполняет корутину до её завершения.
--
-- Переданные события и аргументы возвращаются
-- в корутину после каждого yield.
--
-- Поведение адаптировано для обработки событий OpenOS.

function process.internal.continue(co, ...)
  local result = {}

  -- Сохраняем аргументы, включая nil.
  local args = table.pack(...)

  while coroutine.status(co) ~= "dead" do

    result = table.pack(
      coroutine.resume(
        co,
        table.unpack(args, 1, args.n)
      )
    )

    if coroutine.status(co) ~= "dead" then

      -- Передаём управление вызывающей корутине.
      args = table.pack(
        coroutine.yield(
          table.unpack(result, 2, result.n)
        )
      )

    elseif not result[1] then

      -- Выводим ошибку выполнения.
      io.stderr:write(
        tostring(result[2])
      )
    end
  end

  return table.unpack(
    result,
    2,
    result.n
  )
end

-- =========================================================
-- Удаление дескриптора
-- =========================================================

-- Удаляет дескриптор из списка процесса.
--
-- handle:
--   Дескриптор.
--
-- proc:
--   Информация о процессе. Если не передана,
--   используется текущий процесс.

function process.removeHandle(handle, proc)
  local info = proc or process.info()

  if not info then
    return
  end

  local handles = info.data.handles

  for pos, h in ipairs(handles) do
    if h == handle then
      return table.remove(handles, pos)
    end
  end
end

-- =========================================================
-- Регистрация дескриптора
-- =========================================================

-- Регистрирует ресурс процесса.
--
-- При закрытии дескриптора он автоматически
-- удаляется из списка открытых ресурсов.

function process.addHandle(handle, proc)
  local originalClose = handle.close

  local handles = (
    proc or process.info()
  ).data.handles

  table.insert(handles, handle)

  -- Защита от повторного выполнения обёртки.
  local closed = false

  function handle:close(...)
    if closed then
      return
    end

    closed = true

    -- Восстанавливаем исходный метод.
    self.close = originalClose

    -- Удаляем дескриптор из списка процесса.
    process.removeHandle(self, proc)

    -- Вызываем исходную функцию закрытия.
    if originalClose then
      return originalClose(self, ...)
    end
  end

  return handle
end

-- =========================================================
-- Совместимость со старым API
-- =========================================================

-- Старый способ получения информации о процессе.
--
-- Сохранён для обратной совместимости.
-- Предпочтительно использовать process.info().

function process.running(level)
  local info = process.info(level)

  if info then
    return info.path, info.env, info.command
  end
end

-- =========================================================
-- Экспорт библиотеки
-- =========================================================

return process
