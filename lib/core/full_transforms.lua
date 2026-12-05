
local lib = require("transforms")

local adjust = lib.internal.range_adjust
local view = lib.internal.table_view

-- Возвращает часть индексированной таблицы.
-- Работает аналогично string.sub().
function lib.sub(tbl, first, last)
  checkArg(1, tbl, "table")

  local result = {}
  local size = #tbl

  first, last = adjust(first, last, size)
  last = math.min(last, size)

  for i = math.max(first, 1), last do
    result[#result + 1] = tbl[i]
  end

  return result
end

-- Разбивает таблицу на части.
-- partitioner определяет разделители.
--
-- partitioner может быть:
--   function(element, index, table) -> first, last
--   table — список значений-разделителей.
--
-- dropEnds определяет, включать ли разделители в результат.
function lib.partition(tbl, partitioner, dropEnds, first, last)
  checkArg(1, tbl, "table")
  checkArg(2, partitioner, "function", "table")
  checkArg(3, dropEnds, "boolean", "nil")

  if type(partitioner) == "table" then
    return lib.partition(
      tbl,
      function(element, index, current)
        return lib.first(current, partitioner, index)
      end,
      dropEnds,
      first,
      last
    )
  end

  local size = #tbl

  first, last = adjust(first, last, size)

  local current = view(tbl, first, last)
  local result = {}
  local need = true

  -- Создаёт новую часть, если она ещё не создана.
  local function ensurePart()
    if need then
      result[#result + 1] = {}
      need = false
    end
  end

  local i = first

  while i <= last do
    local element = current[i]

    local delimiterStart, delimiterEnd =
      partitioner(element, i, current)

    -- true означает, что текущий элемент является разделителем.
    if delimiterStart == true then
      delimiterStart, delimiterEnd = i, i

    elseif delimiterStart == false then
      delimiterStart, delimiterEnd = nil, nil
    end

    if delimiterStart ~= nil then
      delimiterStart, delimiterEnd =
        adjust(delimiterStart, delimiterEnd, last)

      -- Не обрабатываем уже пройденные разделители.
      delimiterStart =
        delimiterStart >= i and delimiterStart or nil
    end

    if not delimiterStart then
      ensurePart()
      table.insert(result[#result], element)
    else
      -- Добавляем часть перед разделителем.
      local part = lib.sub(
        current,
        i,
        not dropEnds and delimiterEnd or (delimiterStart - 1)
      )

      if #part > 0 then
        ensurePart()

        -- Если предыдущая часть уже содержит элементы,
        -- создаём отдельную часть для нового результата.
        local index = #result

        if #result[index] > 0 then
          index = index + 1
        end

        result[index] = part
      end

      -- Гарантируем продвижение индекса.
      local ensured = math.max(
        math.max(delimiterEnd or delimiterStart, delimiterStart),
        i
      )

      -- Обработка некорректного или обратного диапазона.
      if delimiterEnd
        and delimiterStart
        and delimiterEnd < delimiterStart
        and ensured == i then

        if #result == 0 then
          result[1] = {}
        end

        table.insert(result[#result], element)
      end

      i = ensured
      need = true
    end

    i = i + 1
  end

  return result
end

-- Применяет функцию к каждому элементу таблицы.
--
-- callback(element, index, table) возвращает:
--   value       — значение для результата;
--   key         — необязательный ключ результата.
--
-- Если callback возвращает nil, элемент пропускается.
function lib.foreach(tbl, callback, first, last)
  checkArg(1, tbl, "table")
  checkArg(2, callback, "function", "string")

  local key = callback

  if type(callback) == "string" then
    callback = function(element)
      return element[key]
    end
  end

  local size = #tbl

  first, last = adjust(first, last, size)

  local current = view(tbl, first, last)
  local result = {}

  for i = first, last do
    local value, resultKey = callback(current[i], i, current)

    if value ~= nil then
      if resultKey ~= nil then
        result[resultKey] = value
      else
        result[#result + 1] = value
      end
    end
  end

  return result
end

-- Возвращает элементы, удовлетворяющие условию.
--
-- predicate(element, index, table) должен вернуть true
-- для элементов, которые необходимо сохранить.
function lib.where(tbl, predicate, first, last)
  checkArg(1, tbl, "table")
  checkArg(2, predicate, "function")

  return lib.foreach(
    tbl,
    function(element, index, current)
      if predicate(element, index, current) then
        return element
      end

      return nil
    end,
    first,
    last
  )
end

-- Получает пару ключ-значение по порядковому номеру.
--
-- Использует pairs(), поэтому порядок элементов
-- не гарантирован для обычных таблиц Lua.
--
-- Если элемент не найден, возвращает:
-- nil, количество просмотренных элементов.
function lib.at(tbl, index)
  checkArg(1, tbl, "table")
  checkArg(2, index, "number", "nil")

  local currentIndex = 1

  for key, value in pairs(tbl) do
    if currentIndex == index then
      return key, value
    end

    currentIndex = currentIndex + 1
  end

  return nil, currentIndex - 1
end

return lib
