
local buffer = require("buffer")
local unicode = require("unicode")
local computer = require("computer")

-- =========================================================
-- НАСТРОЙКА ТАЙМ-АУТА
-- =========================================================

-- Получение текущего тайм-аута чтения.
function buffer:getTimeout()
  return self.readTimeout
end

-- Установка тайм-аута чтения.
function buffer:setTimeout(value)
  local timeout = tonumber(value)

  if not timeout or timeout ~= timeout
      or timeout < 0 or timeout == math.huge then
    error("тайм-аут должен быть неотрицательным числом", 2)
  end

  self.readTimeout = timeout
  return self
end

-- =========================================================
-- ПОЗИЦИОНИРОВАНИЕ В ПОТОКЕ
-- =========================================================

function buffer:seek(whence, offset)
  whence = tostring(whence or "cur")

  if whence ~= "set" and whence ~= "cur" and whence ~= "end" then
    error(
      "неверный режим позиционирования: ожидается set, cur или end",
      2
    )
  end

  offset = offset or 0

  checkArg(2, offset, "number")

  if offset ~= offset or offset == math.huge
      or offset == -math.huge or math.floor(offset) ~= offset then
    error("смещение должно быть конечным целым числом", 2)
  end

  -- Перед перемещением записываем накопленные данные.
  if self.mode.w or self.mode.a then
    local result, reason = self:flush()

    if not result then
      return nil, reason
    end

  elseif whence == "cur" then
    -- Учитываем данные, которые уже прочитаны из потока,
    -- но ещё находятся во внутреннем буфере.
    offset = offset - #self.bufferRead
  end

  local result, reason = self.stream:seek(whence, offset)

  if result then
    self.bufferRead = ""
    return result
  end

  return nil, reason
end

-- =========================================================
-- БУФЕРИЗОВАННАЯ ЗАПИСЬ
-- =========================================================

function buffer:buffered_write(arg)
  checkArg(1, arg, "string")

  local result, reason

  if self.bufferMode == "full" then
    -- Полная буферизация.
    if self.bufferSize - #self.bufferWrite < #arg then
      result, reason = self:flush()

      if not result then
        return nil, reason
      end
    end

    -- Большие данные записываем напрямую.
    if #arg > self.bufferSize then
      result, reason = self.stream:write(arg)
    else
      self.bufferWrite = self.bufferWrite .. arg
      result = self
    end

  else
    -- Построчная буферизация.
    -- Ищем последний символ перевода строки.
    local lastNewline = arg:match(".*()\n")

    if lastNewline or #arg > self.bufferSize then
      result, reason = self:flush()

      if not result then
        return nil, reason
      end
    end

    -- Строки с переводом строки сразу отправляются в поток.
    if lastNewline then
      result, reason = self.stream:write(
        arg:sub(1, lastNewline)
      )

      if not result then
        return nil, reason
      end

      arg = arg:sub(lastNewline + 1)
    end

    -- Остаток сохраняем в буфере либо записываем напрямую.
    if #arg > self.bufferSize then
      result, reason = self.stream:write(arg)
    else
      self.bufferWrite = self.bufferWrite .. arg
      result = self
    end
  end

  return result, reason
end

-- =========================================================
-- ЧТЕНИЕ ЧИСЕЛ
-- =========================================================

function buffer:readNumber(readChunk)
  local len, sub

  if self.mode.b then
    -- Бинарный режим: измеряем данные в байтах.
    len = rawlen
    sub = string.sub
  else
    -- Текстовый режим: учитываем Unicode-символы.
    len = unicode.len
    sub = unicode.sub
  end

  local numberText = ""
  local whitespaceDone = false

  -- Просмотр следующего символа без его удаления.
  local function peek()
    if len(self.bufferRead) == 0 then
      local result, reason = readChunk(self)

      if not result then
        return nil, reason
      end
    end

    return sub(self.bufferRead, 1, 1)
  end

  -- Извлечение первого символа буфера.
  local function pop()
    local char = sub(self.bufferRead, 1, 1)

    self.bufferRead = sub(self.bufferRead, 2)

    return char
  end

  while true do
    local char, reason = peek()

    if not char then
      if reason then
        return nil, reason
      end

      break
    end

    -- Пропускаем пробелы перед числом.
    if char:match("%s") then
      if whitespaceDone then
        break
      end

      pop()
    else
      whitespaceDone = true

      -- Проверяем, может ли следующий символ
      -- продолжить корректное числовое значение.
      if not tonumber(numberText .. char .. "0") then
        break
      end

      numberText = numberText .. pop()
    end
  end

  return tonumber(numberText)
end

-- =========================================================
-- ЧТЕНИЕ БАЙТОВ ИЛИ UNICODE-СИМВОЛОВ
-- =========================================================

function buffer:readBytesOrChars(readChunk, n)
  checkArg(2, n, "number")

  if n ~= n or n == math.huge or n == -math.huge
      or math.floor(n) ~= n then
    error("количество символов должно быть целым числом", 2)
  end

  n = math.max(n, 0)

  local len, sub

  if self.mode.b then
    len = rawlen
    sub = string.sub
  else
    len = unicode.len
    sub = unicode.sub
  end

  local data = ""

  while true do
    local currentLength = len(data)
    local needed = n - currentLength

    if needed < 1 then
      break
    end

    -- Получаем следующую порцию данных при необходимости.
    if #self.bufferRead == 0 then
      local result, reason = readChunk(self)

      if not result then
        if reason then
          return nil, reason
        end

        -- Конец потока: возвращаем уже прочитанные данные.
        return currentLength > 0 and data or nil
      end
    end

    local splice = self.bufferRead

    if len(self.bufferRead) > needed then
      splice = sub(self.bufferRead, 1, needed)

      -- Защита от повреждения многобайтового Unicode-символа.
      if len(splice) ~= needed then
        -- Если граница UTF-8 некорректна, сохраняем
        -- целостность данных, даже если вернём больше символов.
        splice = self.bufferRead
      end
    end

    data = data .. splice

    -- Удаляем из буфера именно извлечённые байты.
    self.bufferRead = string.sub(
      self.bufferRead,
      #splice + 1
    )
  end

  return data
end

-- =========================================================
-- ЧТЕНИЕ ВСЕХ ОСТАВШИХСЯ ДАННЫХ
-- =========================================================

function buffer:readAll(readChunk)
  repeat
    local result, reason = readChunk(self)

    if not result then
      if reason then
        return nil, reason
      end

      break
    end
  until false

  local result = self.bufferRead

  self.bufferRead = ""

  return result
end

-- =========================================================
-- ФОРМАТИРОВАННОЕ ЧТЕНИЕ
-- =========================================================

function buffer:formatted_read(readChunk, ...)
  -- Вычисляем абсолютное время окончания ожидания.
  self.timeout = computer.uptime() + self.readTimeout

  local function read(argumentIndex, format)
    if type(format) == "number" then
      return self:readBytesOrChars(readChunk, format)
    end

    if type(format) ~= "string" then
      error(
        "аргумент #" .. argumentIndex ..
        ": недопустимый формат чтения",
        2
      )
    end

    -- Поддержка форматов с символом *.
    local firstIndex = 1

    if unicode.sub(format, 1, 1) == "*" then
      firstIndex = 2
    end

    format = unicode.sub(format, firstIndex, firstIndex)

    if format == "n" then
      return self:readNumber(readChunk)

    elseif format == "l" then
      return self:readLine(true, self.timeout)

    elseif format == "L" then
      return self:readLine(false, self.timeout)

    elseif format == "a" then
      return self:readAll(readChunk)
    end

    error(
      "аргумент #" .. argumentIndex ..
      ": неизвестный формат чтения",
      2
    )
  end

  local results = {}
  local formats = table.pack(...)

  for i = 1, formats.n do
    local result, reason = read(i, formats[i])

    if result ~= nil then
      results[i] = result

    elseif reason then
      return nil, reason

    else
      -- Достигнут конец потока.
      break
    end
  end

  return table.unpack(results, 1, formats.n)
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ РАЗМЕРА БУФЕРА
-- =========================================================

function buffer:size()
  local len = self.mode.b and rawlen or unicode.len

  -- Размер данных, уже находящихся в буфере чтения.
  local size = len(self.bufferRead)

  -- Добавляем размер оставшейся части потока.
  if self.stream.size then
    local streamSize, reason = self.stream:size()

    if streamSize == nil then
      return nil, reason
    end

    if type(streamSize) ~= "number" then
      return nil, "поток вернул некорректный размер"
    end

    size = size + streamSize
  end

  return size
end
