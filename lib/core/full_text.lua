
local text = require("text")
local tx = require("transforms")
local unicode = require("unicode")
local process = require("process")
local buffer = require("buffer")

-------------------------------------------------------------------------------
-- Разбор текста на слова.
--
-- Пробелы используются как разделители.
-- Текст внутри кавычек сохраняется как единая часть.
-- options предназначен для внутренних параметров библиотеки.
-------------------------------------------------------------------------------

function text.tokenize(value, options)
  checkArg(1, value, "string")
  checkArg(2, options, "table", "nil")

  options = options or {}

  local tokens, reason = text.internal.tokenize(value, options)

  if type(tokens) ~= "table" then
    return nil, reason
  end

  if options.doNotNormalize then
    return tokens
  end

  return text.internal.normalize(tokens)
end

-------------------------------------------------------------------------------
-- Разделение строки по разделителям.
--
-- В отличие от tokenize(), сохраняет пробелы и другие символы.
-- Разделители включаются в результат, если dropDelims не установлен.
-------------------------------------------------------------------------------

function text.split(input, delimiters, dropDelims, di)
  checkArg(1, input, "string")
  checkArg(2, delimiters, "table")
  checkArg(3, dropDelims, "boolean", "nil")
  checkArg(4, di, "number", "nil")

  if #input == 0 then
    return {}
  end

  di = di or 1

  local result = {input}

  if di > #delimiters then
    return result
  end

  -- Добавление части строки в результат.
  local function add(part, index, recursive, first, last)
    local sub = part:sub(first, last)

    if #sub == 0 then
      return index
    end

    local parts = recursive
      and text.split(sub, delimiters, dropDelims, recursive)
      or {sub}

    for i = 1, #parts do
      table.insert(result, index + i - 1, parts[i])
    end

    return index + #parts
  end

  local i = 1
  local delimiter = delimiters[di]

  while true do
    local part = table.remove(result, i)

    if not part then
      break
    end

    local first, last = part:find(delimiter)

    if first and last and last ~= 0 then
      -- Найден разделитель.

      -- Часть до разделителя.
      i = add(part, i, di + 1, 1, first - 1)

      -- Сам разделитель.
      if not dropDelims then
        i = add(part, i, false, first, last)
      end

      -- Часть после разделителя.
      i = add(part, i, di, last + 1)
    else
      -- Разделитель не найден: проверяем следующий.
      i = add(part, i, di + 1, 1, #part)
    end
  end

  return result
end

-------------------------------------------------------------------------------
-- Разделение слов по разделителям.
--
-- Разделители становятся отдельными словами.
-- Части внутри кавычек не разделяются.
-------------------------------------------------------------------------------

function text.internal.splitWords(words, delimiters)
  checkArg(1, words, "table")
  checkArg(2, delimiters, "table")

  local splitWords = {}
  local nextWord

  local function addPart(part)
    if nextWord then
      splitWords[#splitWords + 1] = {}
    end

    table.insert(splitWords[#splitWords], part)
    nextWord = false
  end

  for wordIndex = 1, #words do
    local word = words[wordIndex]

    nextWord = true

    for partIndex = 1, #word do
      local part = word[partIndex]
      local quote = part.qr

      if quote then
        -- Закавыченные части не разделяются.
        addPart(part)
      else
        local parts = text.split(part.txt, delimiters)

        tx.foreach(parts, function(subText)
          local isDelimiter =
            #text.split(subText, delimiters, true) == 0

          nextWord = nextWord or isDelimiter

          addPart({
            txt = subText,
            qr = quote
          })

          nextWord = isDelimiter
        end)
      end
    end
  end

  return splitWords
end

-------------------------------------------------------------------------------
-- Нормализация разобранных слов.
--
-- omitQuotes = true удаляет символы кавычек.
-------------------------------------------------------------------------------

function text.internal.normalize(words, omitQuotes)
  checkArg(1, words, "table")
  checkArg(2, omitQuotes, "boolean", "nil")

  local normalized = {}

  for _, word in ipairs(words) do
    local parts = {}

    for _, part in ipairs(word) do
      local value

      if not omitQuotes and part.qr then
        value = {
          part.qr[1],
          part.txt,
          part.qr[2]
        }
      else
        value = {part.txt}
      end

      parts = tx.concat(parts, value)
    end

    normalized[#normalized + 1] = table.concat(parts)
  end

  return normalized
end

-------------------------------------------------------------------------------
-- Базовые методы текстового потока.
-------------------------------------------------------------------------------

function text.internal.stream_base(binary)
  return {
    binary = binary,

    plen = binary and string.len or unicode.len,
    psub = binary and string.sub or unicode.sub,

    -- Перемещение указателя потока.
    seek = function(handle, whence, to)
      if not handle.txt then
        return nil, "bad file descriptor"
      end

      if whence ~= "cur"
        and whence ~= "set"
        and whence ~= "end" then
        return nil, "invalid whence"
      end

      to = to or 0

      if type(to) ~= "number" then
        return nil, "invalid offset"
      end

      local offset = handle:indexbytes()

      if whence == "cur" then
        offset = offset + to
      elseif whence == "set" then
        offset = to
      elseif whence == "end" then
        offset = handle.len + to
      end

      offset = math.max(0, math.min(offset, handle.len))

      handle:byteindex(offset)

      return offset
    end,

    -- Получение текущей позиции в байтах.
    indexbytes = function(handle)
      return #handle.psub(
        handle.txt,
        1,
        handle.index
      )
    end,

    -- Перевод позиции в байтах в позицию символа.
    byteindex = function(handle, offset)
      local sub = string.sub(handle.txt, 1, offset)

      handle.index = handle.plen(sub)
    end
  }
end

-------------------------------------------------------------------------------
-- Создание потока для чтения строки.
-------------------------------------------------------------------------------

function text.internal.reader(txt, mode)
  checkArg(1, txt, "string")
  checkArg(2, mode, "string", "nil")

  mode = mode or "r"

  local reader = setmetatable({
    txt = txt,
    len = #txt,
    index = 0,

    read = function(handle, n)
      checkArg(1, n, "number")

      if not handle.txt then
        return nil, "bad file descriptor"
      end

      if n < 0 then
        return nil, "invalid read size"
      end

      if handle.index >= handle.plen(handle.txt) then
        return nil
      end

      local result = handle.psub(
        handle.txt,
        handle.index + 1,
        handle.index + n
      )

      handle.index = handle.index + handle.plen(result)

      return result
    end,

    close = function(handle)
      if not handle.txt then
        return nil, "bad file descriptor"
      end

      handle.txt = nil

      return true
    end
  }, {
    __index = text.internal.stream_base(
      mode:match("b") ~= nil
    )
  })

  return process.addHandle(
    buffer.new(
      mode:match("[rb]+"),
      reader
    )
  )
end

-------------------------------------------------------------------------------
-- Создание потока для записи строки.
--
-- ostream — функция или вызываемый объект, который получает
-- итоговую строку при закрытии потока.
-------------------------------------------------------------------------------

function text.internal.writer(ostream, mode, appendTxt)
  checkArg(1, ostream, "function", "table")
  checkArg(2, mode, "string", "nil")
  checkArg(3, appendTxt, "string", "nil")

  mode = mode or "w"

  if type(ostream) == "table" then
    local mt = getmetatable(ostream)

    if type(mt) ~= "table" then
      error("bad argument #1 (callable table expected)", 2)
    end

    checkArg(1, mt.__call, "function")
  end

  local writer = setmetatable({
    txt = "",
    index = 0,
    len = 0,

    write = function(handle, ...)
      if not handle.txt then
        return nil, "bad file descriptor"
      end

      local prefix = handle.psub(
        handle.txt,
        1,
        handle.index
      )

      local suffix = handle.psub(
        handle.txt,
        handle.index + 1
      )

      local values = {}

      for i = 1, select("#", ...) do
        values[#values + 1] = select(i, ...)
      end

      local value = table.concat(values)

      handle.index = handle.index + handle.plen(value)
      handle.txt = prefix .. value .. suffix
      handle.len = #handle.txt

      return true
    end,

    close = function(handle)
      if not handle.txt then
        return nil, "bad file descriptor"
      end

      local success, reason = pcall(
        ostream,
        (appendTxt or "") .. handle.txt
      )

      if not success then
        return nil, tostring(reason)
      end

      handle.txt = nil

      return true
    end
  }, {
    __index = text.internal.stream_base(
      mode:match("b") ~= nil
    )
  })

  return process.addHandle(
    buffer.new(
      mode:match("[awb]+"),
      writer
    )
  )
end

-------------------------------------------------------------------------------
-- Замена символов табуляции пробелами.
--
-- tabWidth — ширина табуляции.
-- Позиция рассчитывается относительно начала текущей строки.
-------------------------------------------------------------------------------

function text.detab(value, tabWidth)
  checkArg(1, value, "string")
  checkArg(2, tabWidth, "number", "nil")

  tabWidth = math.floor(tabWidth or 8)

  if tabWidth < 1 then
    error("tabWidth must be greater than zero", 2)
  end

  local result = {}
  local column = 0

  for i = 1, unicode.len(value) do
    local char = unicode.sub(value, i, i)

    if char == "\t" then
      local spaces = tabWidth - (column % tabWidth)

      result[#result + 1] = string.rep(" ", spaces)
      column = column + spaces

    else
      result[#result + 1] = char

      if char == "\n" then
        column = 0
      else
        column = column + unicode.wlen(char)
      end
    end
  end

  return table.concat(result)
end

-------------------------------------------------------------------------------
-- Выравнивание текста по левому краю.
-------------------------------------------------------------------------------

function text.padLeft(value, length)
  checkArg(1, value, "string", "nil")
  checkArg(2, length, "number")

  length = math.max(0, math.floor(length))

  local width = value and unicode.wlen(value) or 0
  local padding = math.max(0, length - width)

  return string.rep(" ", padding) .. (value or "")
end

-------------------------------------------------------------------------------
-- Выравнивание текста по правому краю.
-------------------------------------------------------------------------------

function text.padRight(value, length)
  checkArg(1, value, "string", "nil")
  checkArg(2, length, "number")

  length = math.max(0, math.floor(length))

  local width = value and unicode.wlen(value) or 0
  local padding = math.max(0, length - width)

  return (value or "") .. string.rep(" ", padding)
end

-------------------------------------------------------------------------------
-- Перенос текста по заданной ширине.
--
-- Возвращает:
--   line       — текущую строку;
--   remainder — оставшийся текст;
--   newline    — был ли перенос строки в исходном тексте.
-------------------------------------------------------------------------------

function text.wrap(value, width, maxWidth)
  checkArg(1, value, "string")
  checkArg(2, width, "number")
  checkArg(3, maxWidth, "number")

  width = math.floor(width)
  maxWidth = math.floor(maxWidth)

  if width < 1 or maxWidth < 1 then
    error("width and maxWidth must be greater than zero", 2)
  end

  local line, newline = value:match("([^\r\n]*)(\r?\n?)")

  if unicode.wlen(line) > width then
    local partial = unicode.wtrunc(line, width)

    local wrapped = partial:match(
      "(.*[^a-zA-Z0-9._()'`=])"
    )

    if wrapped or unicode.wlen(line) > maxWidth then
      partial = wrapped or partial

      return
        partial,
        unicode.sub(value, unicode.len(partial) + 1),
        true
    else
      -- Слово не помещается в текущую строку.
      return "", value, true
    end
  end

  local start = unicode.len(line) + unicode.len(newline) + 1

  return
    line,
    start <= unicode.len(value)
      and unicode.sub(value, start)
      or nil,
    unicode.len(newline) > 0
end

-------------------------------------------------------------------------------
-- Итератор строк с автоматическим переносом.
-------------------------------------------------------------------------------

function text.wrappedLines(value, width, maxWidth)
  checkArg(1, value, "string")
  checkArg(2, width, "number")
  checkArg(3, maxWidth, "number")

  local previous

  return function()
    if not value then
      return nil
    end

    local line, remainder = text.wrap(
      value,
      width,
      maxWidth
    )

    -- Защита от бесконечного цикла, если перенос
    -- не смог продвинуться по исходному тексту.
    if line == "" and remainder == value then
      local result = value
      value = nil
      return result
    end

    previous = value
    value = remainder

    if value == previous then
      value = nil
    end

    return line
  end
end
