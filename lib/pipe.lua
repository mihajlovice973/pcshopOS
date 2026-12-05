
local process = require("process")
local shell = require("shell")
local buffer = require("buffer")
local command_result_as_code = require("sh").internal.command_result_as_code

local pipe = {}

-- Получаем обработчик корутин корневого процесса.
-- Он необходим для управления вложенными стеками корутин.
local _root_co = assert(
  process.info(),
  "process metadata failed to load"
).data.coroutine_handler

-------------------------------------------------------------------------------
-- Создание стека корутин
-------------------------------------------------------------------------------

-- root может быть корутиной или функцией.
--
-- Создаёт специальный обработчик корутин для процесса.
-- Он позволяет правильно обрабатывать переключения между процессами,
-- включая естественные yield и запросы данных из конвейера.

function pipe.createCoroutineStack(root, env, name)
  checkArg(1, root, "thread", "function")

  -- Если передана функция, создаём для неё процесс.
  if type(root) == "function" then
    root = assert(
      process.load(root, env, nil, name or "pipe"),
      "failed to load proc data for given function"
    )
  end

  -- Проверяем, что корутина зарегистрирована как процесс.
  local proc = assert(
    process.list[root],
    "coroutine must be a process thread else the parent process is corrupted"
  )

  -- Создаём обработчик, наследующий методы корневого обработчика.
  local pco = setmetatable({
    root = root
  }, {
    __index = _root_co
  })

  proc.data.coroutine_handler = pco

  -- Передача управления корневому обработчику.
  function pco.yield(...)
    return _root_co.yield(nil, ...)
  end

  -- Передача управления за пределы текущей корутины.
  function pco.yield_past(co, ...)
    return _root_co.yield(co, ...)
  end

  -- Продолжение выполнения другой корутины.
  function pco.resume(co, ...)
    checkArg(1, co, "thread")

    local args = table.pack(...)

    while true do
      -- Повторяем resume при последовательных системных yield.
      local result = table.pack(
        _root_co.resume(
          co,
          table.unpack(args, 1, args.n)
        )
      )

      local target =
        result[2] == true and pco.root or result[2]

      -- Возвращаем результат, если корутина завершилась
      -- или при выполнении произошла ошибка.
      if not result[1] or _root_co.status(co) == "dead" then
        return table.unpack(result, 1, result.n)

      -- Если управление запрашивает другая корутина,
      -- передаём ей управление.
      elseif target and target ~= co then
        args = table.pack(
          _root_co.yield(
            table.unpack(result, 2, result.n)
          )
        )

      else
        return true, table.unpack(result, 3, result.n)
      end
    end
  end

  return pco
end

-------------------------------------------------------------------------------
-- Поток передачи данных между процессами
-------------------------------------------------------------------------------

local pipe_stream = {

  -- Продолжает выполнение следующего процесса.
  --
  -- exit определяет, нужно ли завершить текущий процесс
  -- при закрытии или аварийном завершении следующего.

  continue = function(self, exit)
    local result = table.pack(
      coroutine.resume(self.next)
    )

    while true do

      -- Если следующий процесс завершился,
      -- закрываем поток.
      if coroutine.status(self.next) == "dead" then
        self:close()

        -- При закрытии конвейера необходимо завершить
        -- текущий процесс.
        --
        -- Например:
        -- cat large_file.txt | head
        --
        -- Когда head завершится, cat также должен остановиться.

        result[1] = nil
      end

      -- Следующий процесс завершился или произошла ошибка.
      if not result[1] then
        if exit then
          os.exit(
            command_result_as_code(result[2])
          )
        end

        return self
      end

      -- Если следующий процесс ожидает чтения,
      -- возвращаем управление текущему процессу.
      if self.read_mode then
        return self
      end

      -- Следующий процесс запросил естественный yield.
      --
      -- yield_past(true) завершает текущий стек корутин
      -- и передаёт управление вызывающему обработчику.

      result = table.pack(
        coroutine.yield_past(
          true,
          table.unpack(result, 2, result.n)
        )
      )

      -- Возобновляем следующий процесс,
      -- передавая ему полученные аргументы.
      --
      -- Запрос мог быть связан с ожиданием события.

      result = table.pack(
        coroutine.resume(
          self.next,
          table.unpack(result, 1, result.n)
        )
      )
    end
  end,

  -- Закрывает поток.
  close = function(self)
    self.closed = true

    -- Если следующий процесс приостановлен,
    -- продолжаем его выполнение для корректного завершения.
    if coroutine.status(self.next) == "suspended" then
      self:continue()
    end
  end,

  -- Перемещение по потоку не поддерживается.
  seek = function()
    return nil, "bad file descriptor"
  end,

  -- Запись данных в поток.
  write = function(self, value)
    if self.closed then

      -- Если следующий процесс ещё работает,
      -- попытка записи в закрытый поток является ошибкой.
      if coroutine.status(self.next) ~= "dead" then
        io.stderr:write(
          "attempt to use a closed stream\n"
        )

        os.exit(1)
      end

    else

      -- Добавляем данные в буфер.
      self.buffer = self.buffer .. value

      -- Передаём управление следующему процессу.
      return self:continue(true)
    end

    -- Следующий процесс завершился.
    -- Прерываем текущий процесс по аналогии с SIGPIPE.
    os.exit(0)
  end,

  -- Чтение данных из потока.
  read = function(self, n)
    if self.closed then
      return nil
    end

    -- Если буфер пуст, запрашиваем новые данные.
    if self.buffer == "" then

      -- Отмечаем, что следующий процесс ожидает чтения.
      --
      -- Это позволяет отличить запрос данных от обычного yield.

      self.read_mode = true

      -- Запрашиваем выполнение предыдущего процесса.
      -- self.next является первым процессом в стеке.
      coroutine.yield_past(self.next)

      self.read_mode = false
    end

    -- Извлекаем данные из буфера.
    local result = string.sub(
      self.buffer,
      1,
      n
    )

    -- Удаляем прочитанные данные.
    self.buffer = string.sub(
      self.buffer,
      n + 1
    )

    return result
  end
}

-------------------------------------------------------------------------------
-- Создание цепочки конвейера
-------------------------------------------------------------------------------

-- Соединяет процессы в конвейер:
--
-- program1 | program2 | ... | programN
--
-- Вывод каждого процесса передаётся на вход следующего.

function pipe.buildPipeChain(progs)
  local chain = {}
  local prev_piped_stream

  for i = 1, #progs do
    local thread = progs[i]

    -- Создаём стек корутин.
    --
    -- Это необходимо, если процесс A записывает данные,
    -- а процесс B выполняет естественный yield.

    pipe.createCoroutineStack(thread)

    chain[i] = thread

    local proc = process.info(thread)
    local pio = proc.data.io

    local piped_stream

    -- Для всех процессов, кроме последнего,
    -- создаём поток вывода в следующий процесс.
    if i < #progs then

      local handle = setmetatable({
        buffer = ""
      }, {
        __index = pipe_stream
      })

      -- Регистрируем поток как ресурс процесса.
      process.addHandle(handle, proc)

      -- Создаём буферизованный поток.
      piped_stream = buffer.new("rw", handle)

      piped_stream:setvbuf("no", 1024)

      -- Стандартный вывод текущего процесса.
      pio[1] = piped_stream
    end

    -- Если предыдущий процесс уже создал поток,
    -- подключаем его к стандартному вводу текущего процесса.
    if prev_piped_stream then

      prev_piped_stream.stream.next = thread

      -- Стандартный ввод текущего процесса.
      pio[0] = prev_piped_stream
    end

    prev_piped_stream = piped_stream
  end

  return chain
end

-------------------------------------------------------------------------------
-- Поток управления popen
-------------------------------------------------------------------------------

local chain_stream = {

  -- Чтение из процесса.
  read = function(self, value, ...)
    if self.io_stream.closed then
      return nil
    end

    -- Возобновляем выполнение процесса.
    self.ready = false

    local ret = table.pack(
      coroutine.resume(
        self.pco.root,
        value,
        ...
      )
    )

    -- Если процесс завершился, возвращаем EOF.
    if coroutine.status(self.pco.root) == "dead" then
      return nil

    elseif not ret[1] then
      return table.unpack(ret, 1, ret.n)
    end

    -- Если процесс вернулся без выполнения операции ввода-вывода,
    -- передаём управление вызывающему коду и продолжаем чтение.
    if not self.ready then
      return self:read(
        coroutine.yield()
      )
    end

    return ret[2]
  end,

  -- Запись в процесс.
  write = function(self, ...)
    return self:read(...)
  end,

  -- Закрытие потока.
  close = function(self)
    self.io_stream:close()
  end
}

-------------------------------------------------------------------------------
-- Запуск процесса с программным доступом к потоку
-------------------------------------------------------------------------------

-- Запускает программу и возвращает буферизованный поток.
--
-- prog:
--   Команда для выполнения.
--
-- mode:
--   "r" — чтение вывода программы;
--   "w" — запись во ввод программы.
--
-- env:
--   Окружение программы.

function pipe.popen(prog, mode, env)
  mode = mode or "r"

  -- Проверяем режим открытия.
  if mode ~= "r" and mode ~= "w" then
    return nil,
      "bad argument #2: invalid mode "
      .. tostring(mode)
      .. " must be r or w"
  end

  local r = mode == "r"

  local chain = {}

  -- Создаём процесс команды.
  --
  -- shell.execute запускается внутри функции,
  -- чтобы передать команду и окружение.
  --
  -- Если командный процесс будет вторым в цепочке,
  -- потребуется дополнительная передача начальных аргументов.

  local cmd_proc = process.load(
    function()
      return shell.execute(prog, env)
    end,
    nil,
    nil,
    prog
  )

  -- Создаём управляющий поток.
  local stream = setmetatable({}, {
    __index = chain_stream
  })

  -- Создаём отдельный процесс для обработки ввода-вывода.
  local pipe_proc = process.load(
    function()

      local n = r and 0 or ""
      local key = r and "read" or "write"

      local ios = stream.io_stream

      while not ios.closed do

        -- Читаем данные из конвейера
        -- или записываем их в конвейер.
        local ret = table.pack(
          ios[key](ios, n)
        )

        stream.ready = true

        -- Передаём управление за пределы цепочки.
        n = coroutine.yield_past(
          chain[1],
          table.unpack(ret, 1, ret.n)
        )
      end
    end,
    nil,
    nil,
    "pipe_handler"
  )

  -- Определяем порядок процессов.
  --
  -- Режим чтения:
  --   команда -> обработчик потока
  --
  -- Режим записи:
  --   обработчик потока -> команда

  chain[r and 1 or 2] = cmd_proc
  chain[r and 2 or 1] = pipe_proc

  -- Соединяем процессы.
  pipe.buildPipeChain(chain)

  -- Получаем информацию о командном процессе.
  local cmd_data = process.info(chain[1]).data

  local cmd_stack = cmd_data.coroutine_handler

  -- Сохраняем ссылки на поток и обработчик корутин.
  stream.io_stream = cmd_data.io[1].stream
  stream.pco = cmd_stack

  -- Запускаем командный процесс.
  cmd_stack.resume(cmd_stack.root)

  -- Создаём буферизованный поток для пользователя.
  local buffered_stream = buffer.new(mode, stream)

  buffered_stream:setvbuf("no", 1024)

  return buffered_stream
end

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return pipe
