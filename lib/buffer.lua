
--[[
  pcshopOS — Буферизованные файловые потоки
  -----------------------------------------
  Библиотека для работы с потоками ввода-вывода.

  Основные возможности:
    buffer.new()       — создание буферизованного потока;
    buffer:read()      — чтение данных;
    buffer:readLine()  — чтение строки;
    buffer:write()     — запись данных;
    buffer:flush()     — сброс буфера записи;
    buffer:close()     — закрытие потока;
    buffer:lines()     — построчное чтение;
    buffer:setvbuf()   — настройка режима буферизации.

  Режимы буферизации:
    no   — без буферизации;
    full — полная буферизация;
    line — построчная буферизация.

  Зависимости:
    computer
    unicode
    /lib/core/full_buffer.lua

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local computer = require("computer")
local unicode = require("unicode")

local buffer = {}

-------------------------------------------------------------------------------
-- Метатаблица файлового потока
-------------------------------------------------------------------------------

local metatable = {
  __index = buffer,

  -- Скрываем настоящую метатаблицу.
  -- Другие библиотеки получают строку "file".
  __metatable = "file"
}

-------------------------------------------------------------------------------
-- Создание буферизованного потока
-------------------------------------------------------------------------------

-- Создаёт новый буферизованный поток.
--
-- Аргументы:
--   mode   — режим работы потока;
--   stream — исходный поток.
--
-- Примеры:
--   buffer.new("r", stream)
--   buffer.new("w", stream)
--   buffer.new("rw", stream)
--
-- Режимы:
--   r — чтение;
--   w — запись;
--   a — добавление.
--
-- Возвращает объект файлового потока.

function buffer.new(mode, stream)
  checkArg(1, mode, "string", "nil")
  checkArg(2, stream, "table")

  mode = mode or "r"

  -- Поток должен предоставлять функцию закрытия.
  if type(stream.close) ~= "function" then
    error("stream must provide a close method", 2)
  end

  -- Определяем размер буфера.
  --
  -- Минимум: 512 байт.
  -- Максимум: 8192 байта.
  --
  -- Округление необходимо, чтобы размер буфера
  -- всегда был целым числом.

  local freeMemory = computer.freeMemory() or 4096

  local bufferSize = math.floor(
    math.max(
      512,
      math.min(
        8 * 1024,
        freeMemory / 8
      )
    )
  )

  local result = {
    closed = false,
    tty = false,

    mode = {},

    stream = stream,

    bufferRead = "",
    bufferWrite = "",

    bufferSize = bufferSize,
    bufferMode = "full",

    readTimeout = math.huge
  }

  -- Разбираем режим работы.
  for i = 1, unicode.len(mode) do
    result.mode[
      unicode.sub(mode, i, i)
    ] = true
  end

  ---------------------------------------------------------------------------
  -- Связь закрытия исходного потока с буфером
  ---------------------------------------------------------------------------

  -- При закрытии исходного потока сначала должен закрыться
  -- буферизованный объект.
  --
  -- При закрытии буферизованного объекта сначала сбрасываются
  -- данные, после чего закрывается исходный поток.

  stream.close = setmetatable({
    close = stream.close,
    parent = result
  }, {
    __call = buffer.close
  })

  return setmetatable(
    result,
    metatable
  )
end

-------------------------------------------------------------------------------
-- Закрытие потока
-------------------------------------------------------------------------------

-- Закрывает буферизованный поток и исходный поток.
--
-- Функция также используется как __call для stream.close.

function buffer:close()
  -- Проверяем, вызвана ли функция непосредственно
  -- для буферизованного объекта.
  --
  -- У буферизованного объекта getmetatable() возвращает
  -- защищённое значение "file".

  local meta = getmetatable(self)

  if meta == metatable.__metatable then
    return self.stream:close()
  end

  -- Вызов через обёртку исходного потока.
  local parent = self.parent

  if not parent then
    return nil, "bad file descriptor"
  end

  -- Повторное закрытие запрещено.
  if parent.closed then
    return nil, "bad file descriptor"
  end

  ---------------------------------------------------------------------------
  -- Сброс буфера записи
  ---------------------------------------------------------------------------

  local flushResult
  local flushReason

  if parent.mode.w or parent.mode.a then
    flushResult, flushReason = parent:flush()
  end

  ---------------------------------------------------------------------------
  -- Закрытие буферизованного объекта
  ---------------------------------------------------------------------------

  parent.closed = true

  ---------------------------------------------------------------------------
  -- Закрытие исходного потока
  ---------------------------------------------------------------------------

  local closeResult, closeReason

  if self.close then
    closeResult, closeReason = self.close(parent.stream)
  end

  -- Ошибка закрытия исходного потока важнее ошибки сброса.
  if closeResult == nil and closeReason then
    return nil, closeReason
  end

  if flushResult == nil and flushReason then
    return nil, flushReason
  end

  return closeResult
end

-------------------------------------------------------------------------------
-- Сброс буфера записи
-------------------------------------------------------------------------------

-- Отправляет накопленные данные в исходный поток.
--
-- При ошибке данные остаются в буфере, чтобы их можно
-- было попытаться записать повторно.

function buffer:flush()
  if self.closed then
    return nil, "bad file descriptor"
  end

  if #self.bufferWrite > 0 then
    local tmp = self.bufferWrite

    local result, reason = self.stream:write(tmp)

    if not result then
      return nil, reason or "bad file descriptor"
    end

    -- Очищаем буфер только после успешной записи.
    self.bufferWrite = ""
  end

  return self
end

-------------------------------------------------------------------------------
-- Построчное чтение
-------------------------------------------------------------------------------

-- Возвращает итератор для последовательного чтения строк.
--
-- Аргументы передаются непосредственно в read().
--
-- Пример:
--
--   for line in file:lines() do
--     print(line)
--   end

function buffer:lines(...)
  local args = table.pack(...)

  return function()
    local result = table.pack(
      self:read(
        table.unpack(args, 1, args.n)
      )
    )

    if not result[1] and result[2] then
      error(result[2])
    end

    return table.unpack(
      result,
      1,
      result.n
    )
  end
end

-------------------------------------------------------------------------------
-- Чтение очередной порции данных
-------------------------------------------------------------------------------

-- Читает данные из исходного потока и добавляет их
-- в буфер чтения.
--
-- Используется readLine() и formatted_read().

local function readChunk(self)
  if self.closed then
    return nil, "bad file descriptor"
  end

  -- Проверяем тайм-аут, если он установлен.
  if self.timeout
    and computer.uptime() > self.timeout then

    error("timeout")
  end

  local result, reason = self.stream:read(
    math.max(1, self.bufferSize)
  )

  if result then
    -- Пустая строка не содержит новых данных.
    -- Возвращаем ошибку, чтобы избежать бесконечного цикла.
    if result == "" then
      return nil, "empty read"
    end

    self.bufferRead = self.bufferRead .. result

    return self
  end

  -- Ошибка или конец потока.
  return result, reason
end

-------------------------------------------------------------------------------
-- Чтение строки
-------------------------------------------------------------------------------

-- Читает одну строку из потока.
--
-- Аргументы:
--   chop    — удалять ли символ окончания строки;
--   timeout — тайм-аут чтения в секундах.
--
-- Поддерживаемые окончания строк:
--   LF   (\n)
--   CR   (\r)
--   CRLF (\r\n)

function buffer:readLine(chop, timeout)
  if self.closed then
    return nil, "bad file descriptor"
  end

  -- Устанавливаем абсолютное время окончания ожидания.
  self.timeout = timeout
    or (computer.uptime() + self.readTimeout)

  local start = 1

  while true do
    local buf = self.bufferRead

    -- Ищем символ окончания строки.
    local i = buf:find(
      "[\r\n]",
      start
    )

    local c = i and buf:sub(i, i)

    local is_cr = c == "\r"

    -- Если найден CR в конце буфера, необходимо
    -- прочитать ещё данные: следующий символ может быть LF.

    if i and (not is_cr or i < #buf) then
      local n = buf:sub(i + 1, i + 1)

      if is_cr and n == "\n" then
        c = c .. n
      end

      local result = buf:sub(1, i - 1)
        .. (chop and "" or c)

      -- Удаляем прочитанную строку из буфера.
      self.bufferRead = buf:sub(
        i + #c
      )

      return result
    else
      -- Если последний символ CR, повторно проверим
      -- его после получения следующей порции данных.

      start = #self.bufferRead - (is_cr and 1 or 0)

      local result, reason = readChunk(self)

      if not result then
        if reason then
          return result, reason
        end

        -- Конец потока.
        -- Возвращаем оставшиеся данные, если они есть.

        result = #self.bufferRead > 0
          and self.bufferRead
          or nil

        self.bufferRead = ""

        return result
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Чтение данных
-------------------------------------------------------------------------------

-- Читает данные из потока.
--
-- Без аргументов возвращает одну строку.
-- С аргументами использует formatted_read().
--
-- Поддержка форматированного чтения реализована
-- в full_buffer.lua.

function buffer:read(...)
  if self.closed then
    return nil, "bad file descriptor"
  end

  if not self.mode.r then
    return nil, "read mode was not enabled for this stream"
  end

  -- Перед чтением необходимо отправить накопленные
  -- данные записи, если поток открыт для записи.

  if self.mode.w or self.mode.a then
    local result, reason = self:flush()

    if not result then
      return nil, reason
    end
  end

  -- Чтение строки по умолчанию.
  if select("#", ...) == 0 then
    return self:readLine(true)
  end

  -- Форматированное чтение.
  return self:formatted_read(
    readChunk,
    ...
  )
end

-------------------------------------------------------------------------------
-- Настройка буферизации
-------------------------------------------------------------------------------

-- Устанавливает режим буферизации.
--
-- Аргументы:
--   mode — режим буферизации;
--   size — размер буфера в байтах.
--
-- Режимы:
--   no   — отключить буферизацию;
--   full — полная буферизация;
--   line — построчная буферизация.

function buffer:setvbuf(mode, size)
  if self.closed then
    return nil, "bad file descriptor"
  end

  mode = mode or self.bufferMode
  size = size or self.bufferSize

  assert(
    mode == "no"
      or mode == "full"
      or mode == "line",

    "bad argument #1 (no, full or line expected, got "
      .. tostring(mode)
      .. ")"
  )

  if mode ~= "no" then
    assert(
      type(size) == "number"
        and size > 0
        and size == math.floor(size),

      "bad argument #2 (positive integer expected, got "
        .. tostring(size)
        .. ")"
    )
  end

  self.bufferMode = mode
  self.bufferSize = size

  return self.bufferMode, self.bufferSize
end

-------------------------------------------------------------------------------
-- Запись данных
-------------------------------------------------------------------------------

-- Записывает данные в поток.
--
-- Числа автоматически преобразуются в строки.
-- Остальные типы данных должны быть строками.
--
-- В зависимости от bufferMode данные:
--   no   — отправляются непосредственно в поток;
--   full — записываются через буфер;
--   line — обрабатываются построчно.
--
-- Реализация buffered_write() находится в full_buffer.lua.

function buffer:write(...)
  if self.closed then
    return nil, "bad file descriptor"
  end

  if not self.mode.w and not self.mode.a then
    return nil, "write mode was not enabled for this stream"
  end

  local args = table.pack(...)

  -- Проверяем и преобразуем аргументы.
  for i = 1, args.n do
    if type(args[i]) == "number" then
      args[i] = tostring(args[i])
    end

    checkArg(i, args[i], "string")
  end

  -- Последовательно записываем все аргументы.
  for i = 1, args.n do
    local arg = args[i]

    local result
    local reason

    if self.bufferMode == "no" then
      -- Запись без буферизации.
      result, reason = self.stream:write(arg)
    else
      -- Буферизованная запись.
      result, reason = buffer.buffered_write(
        self,
        arg
      )
    end

    if not result then
      return nil, reason or "bad file descriptor"
    end
  end

  return self
end

-------------------------------------------------------------------------------
-- Дополнительные функции
-------------------------------------------------------------------------------

-- Отложенная загрузка расширенных возможностей.
--
-- full_buffer.lua дополняет библиотеку методами:
--   formatted_read()
--   buffered_write()

require("package").delay(
  buffer,
  "/lib/core/full_buffer.lua"
)

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return buffer
