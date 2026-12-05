
--[[
  pcshopOS
  Системная библиотека обработки текста.

  Возможности:
  - Разделение текста на слова и аргументы.
  - Обработка кавычек.
  - Обработка экранированных символов.
  - Разбор специальных операторов командной оболочки.
  - Удаление лишних пробелов.
  - Экранирование специальных символов Lua.
  - Поддержка Unicode.

  Используется:
  - командной оболочкой;
  - системным терминалом;
  - текстовыми библиотеками;
  - системными программами pcshopOS.

  Совместимость: OpenComputers / Lua 5.2
]]

local unicode = require("unicode")
local tx = require("transforms")

local text = {}
text.internal = {}

local string = string
local table = table
local type = type
local tostring = tostring

-- =========================================================
-- Синтаксис командной оболочки
-- =========================================================

-- Поддерживаемые операторы:
--
-- >       перенаправление вывода
-- >>      добавление в конец файла
-- <       перенаправление ввода
-- &       выполнение в фоне
-- &&      выполнение при успехе предыдущей команды
-- |       передача вывода следующей команде
-- ||      выполнение при ошибке предыдущей команды
-- ;       разделитель команд
--
-- Формат и порядок шаблонов сохраняются
-- для совместимости с командной оболочкой.

text.syntax = {
  "^%d?>>?&%d+",
  "^%d?>>?",
  ">>?",
  "<%&%d+",
  "<",
  ";",
  "&&",
  "||?"
}

-- =========================================================
-- Удаление пробелов
-- =========================================================

-- Удаляет пробелы в начале и конце строки.
--
-- Пример:
-- text.trim("  привет  ")
-- Результат: "привет"

function text.trim(value)
  checkArg(1, value, "string")

  local from = string.match(value, "^%s*()")

  if from > #value then
    return ""
  end

  return string.match(value, ".*%S", from)
end

-- =========================================================
-- Экранирование специальных символов
-- =========================================================

-- Превращает специальные символы Lua
-- в обычные символы для поиска.
--
-- Используется командной оболочкой.

function text.escapeMagic(txt)
  checkArg(1, txt, "string")

  return txt:gsub(
    '[%(%)%.%%%+%-%*%?%[%^%$]',
    '%%%1'
  )
end

-- Удаляет экранирование специальных символов Lua.
--
-- Обратное преобразование для escapeMagic.

function text.removeEscapes(txt)
  checkArg(1, txt, "string")

  return txt:gsub(
    "%%([%(%)%.%%%+%-%*%?%[%^%$])",
    "%1"
  )
end

-- =========================================================
-- Добавление текстового фрагмента
-- =========================================================

-- Каждый элемент токена имеет структуру:
--
-- {
--   txt = "текст",
--   qr = правило_кавычек
-- }
--
-- Фрагменты с одинаковыми правилами кавычек
-- объединяются в один элемент.

local function append(dst, txt, qr)
  local size = #dst
  local last = dst[size]

  if not last or last.qr ~= qr then
    dst[size + 1] = {
      txt = txt,
      qr = qr
    }
  else
    last.txt = last.txt .. txt
  end
end

-- =========================================================
-- Разделение текста на слова
-- =========================================================

-- Разбирает строку с учетом кавычек,
-- пробелов и экранирования.
--
-- Поддерживаемые кавычки:
--
-- 'текст' — буквальная строка.
-- "текст" — строка с обработкой экранирования.
-- `текст` — обратные кавычки.
--
-- options:
-- quotes       — пользовательские правила кавычек.
-- show_escapes — сохранять символы экранирования.
--
-- Возвращает:
-- таблицу токенов либо nil и описание ошибки.

function text.internal.words(input, options)
  checkArg(1, input, "string")
  checkArg(2, options, "table", "nil")

  options = options or {}

  local quotes = options.quotes
  local show_escapes = options.show_escapes

  -- Текущие правила кавычек.
  quotes = quotes or {
    {"'", "'", true},
    {'"', '"'},
    {'`', '`'}
  }

  local qr

  local tokens = {}
  local token = {}

  local escaped = false
  local start = -1

  local length = unicode.len(input)

  for i = 1, length do
    local char = unicode.sub(input, i, i)

    if escaped then
      -- Обрабатываем экранированный символ.
      escaped = false

      -- Сохраняем обратный слеш, если:
      -- 1. Включен режим show_escapes.
      -- 2. Активны кавычки с обработкой экранирования,
      --    и символ не является закрывающей кавычкой.
      if show_escapes or (qr and not qr[3] and qr[2] ~= char) then
        append(token, "\\", qr)
      end

      append(token, char, qr)

    elseif char == "\\" and (not qr or not qr[3]) then
      -- Начинаем экранирование.
      escaped = true

    elseif qr and qr[2] == char then
      -- Закрываем кавычки.
      --
      -- Пустая строка в кавычках должна сохраняться
      -- как полноценный аргумент.
      local last = token[#token]

      if not last or last.txt == "" then
        append(token, "", qr)
      end

      qr = nil

    elseif not qr and tx.first(quotes, function(Q)
      qr = Q[1] == char and Q or nil
      return qr
    end) then
      -- Открываем кавычки.
      start = i

    elseif not qr and string.find(char, "%s") then
      -- Пробел завершает текущий токен.
      if #token > 0 then
        tokens[#tokens + 1] = token
      end

      token = {}

    else
      -- Обычный символ.
      append(token, char, qr)
    end
  end

  -- Проверяем незакрытые кавычки.
  if qr then
    return nil,
      "незакрытая кавычка в позиции " .. tostring(start)
  end

  -- Проверяем незавершенное экранирование.
  if escaped then
    return nil,
      "незавершенное экранирование в конце строки"
  end

  -- Добавляем последний токен.
  if #token > 0 then
    tokens[#tokens + 1] = token
  end

  return tokens
end

-- =========================================================
-- Разделение токенов по операторам
-- =========================================================

-- Выполняет полный разбор строки:
-- 1. Разделяет текст на слова.
-- 2. Учитывает кавычки и экранирование.
-- 3. Разделяет специальные операторы оболочки.

function text.internal.tokenize(value, options)
  checkArg(1, value, "string")
  checkArg(2, options, "table", "nil")

  options = options or {}

  local delimiters = options.delimiters
  local custom = not not delimiters

  delimiters = delimiters or text.syntax

  -- Сначала обрабатываем кавычки и пробелы.
  local words, reason = text.internal.words(value, options)

  if type(words) ~= "table" then
    return words, reason
  end

  -- Формируем список символов-разделителей.
  local splitter = text.escapeMagic(
    custom and table.concat(delimiters) or "<>|;&"
  )

  -- Если разделителей нет, возвращаем результат
  -- обычного разделения на слова.
  if #splitter == 0 or not value:find("[" .. splitter .. "]") then
    return words, reason
  end

  -- Дополнительная обработка операторов.
  return text.internal.splitWords(words, delimiters)
end

-- =========================================================
-- Дополнительные системные преобразования
-- =========================================================

-- Подключаем расширенные функции обработки текста.
-- Используется механизм отложенной загрузки pcshopOS.

require("package").delay(
  text,
  "/lib/core/full_text.lua"
)

return text
