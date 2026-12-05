
-- =========================================================
-- pcshopOS: PS — МОНИТОРИНГ СИСТЕМНЫХ ПРОЦЕССОВ
-- =========================================================
-- Назначение:
--   Просмотр запущенных процессов и потоков.
--
-- Возможности:
--   PID       — идентификатор процесса.
--   СОБЫТИЯ   — количество обработчиков событий.
--   ПОТОКИ    — количество дочерних потоков.
--   ДЕСКРИПТ. — количество открытых дескрипторов.
--   КОМАНДА   — команда запущенного процесса.
--
-- Особенности:
--   Древовидное отображение процессов.
--   Определение родительских процессов.
--   Защита от ошибок при чтении внутренних данных.
--
-- Совместимость:
--   Lua / OpenComputers / pcshopOS.
--
-- ВНИМАНИЕ:
--   Используются внутренние структуры process и event.
--   Они не являются официальным стабильным API.
-- =========================================================

local process = require("process")
local unicode = require("unicode")
local event = require("event")

local VERSION = "1.1.0"

-- =========================================================
-- ПОЛУЧЕНИЕ ВНУТРЕННИХ СТРУКТУР
-- =========================================================

local processList = process.list or {}
local eventHandlers = event.handlers or {}

local eventMeta = getmetatable(eventHandlers) or {}

local threadedEvents = eventMeta.threaded == true

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function safeString(value)
  if value == nil then
    return "-"
  end

  local success, result = pcall(tostring, value)

  if success then
    return result
  end

  return "?"
end

local function getLength(value)
  local success, length = pcall(
    unicode.len,
    value
  )

  if success and type(length) == "number" then
    return length
  end

  return #value
end

local function countEntries(tbl)
  if type(tbl) ~= "table" then
    return 0
  end

  local count = 0

  for _ in pairs(tbl) do
    count = count + 1
  end

  return count
end

-- =========================================================
-- ИДЕНТИФИКАТОР ПРОЦЕССА
-- =========================================================

local function threadId(thread, parent)
  if thread ~= nil then
    return safeString(thread):gsub("^thread: 0x", "")
  end

  if parent == nil then
    return "-"
  end

  for handle, info in pairs(processList) do
    if info == parent then
      return threadId(handle)
    end
  end

  return "-"
end

-- =========================================================
-- ПОЛУЧЕНИЕ КОЛИЧЕСТВА ОБРАБОТЧИКОВ СОБЫТИЙ
-- =========================================================

local function getEventCount(info)
  local handlers = {}

  if threadedEvents then
    if type(info.data) == "table" then
      handlers = rawget(info.data, "handlers") or {}
    end
  elseif not info.parent then
    handlers = eventHandlers
  end

  local count = countEntries(handlers)

  return count == 0 and "-" or tostring(count)
end

-- =========================================================
-- ПОЛУЧЕНИЕ КОЛИЧЕСТВА ПОТОКОВ
-- =========================================================

local function getThreadCount(info)
  local data = info.data

  if type(data) ~= "table"
    or type(data.handles) ~= "table" then
    return "-"
  end

  local count = 0

  for _, handle in ipairs(data.handles) do
    local mt = getmetatable(handle)

    if type(mt) == "table" and mt.__status then
      count = count + 1
    end
  end

  return count == 0 and "-" or tostring(count)
end

-- =========================================================
-- ОПРЕДЕЛЕНИЕ РОДИТЕЛЬСКОГО ПРОЦЕССА
-- =========================================================

local function getParent(info)
  for _, processInfo in pairs(processList) do
    local data = processInfo.data

    if type(data) == "table"
      and type(data.handles) == "table" then

      for _, handle in ipairs(data.handles) do
        local mt = getmetatable(handle)

        if type(mt) == "table"
          and mt.__status
          and mt.process == info then

          return threadId(nil, processInfo)
        end
      end
    end
  end

  return threadId(nil, info.parent)
end

-- =========================================================
-- ПОЛУЧЕНИЕ КОЛИЧЕСТВА ДЕСКРИПТОРОВ
-- =========================================================

local function getHandleCount(info)
  if type(info.data) ~= "table"
    or type(info.data.handles) ~= "table" then
    return "-"
  end

  local count = #info.data.handles

  return count == 0 and "-" or tostring(count)
end

-- =========================================================
-- ОПИСАНИЕ ПРОЦЕССА
-- =========================================================

local function getCommand(info)
  return safeString(info.command)
end

-- =========================================================
-- СТРУКТУРА ТАБЛИЦЫ
-- =========================================================

local columns = {
  {
    name = "PID",
    get = function(handle)
      return threadId(handle)
    end
  },
  {
    name = "СОБЫТИЯ",
    get = function(_, info)
      return getEventCount(info)
    end
  },
  {
    name = "ПОТОКИ",
    get = function(_, info)
      return getThreadCount(info)
    end
  },
  {
    name = "ДЕСКРИПТ.",
    get = function(_, info)
      return getHandleCount(info)
    end
  },
  {
    name = "КОМАНДА",
    get = function(_, info)
      return getCommand(info)
    end
  }
}

-- =========================================================
-- СБОР ИНФОРМАЦИИ О ПРОЦЕССАХ
-- =========================================================

local records = {}
local pidMap = {}
local widths = {}

for _, column in ipairs(columns) do
  widths[column.name] = getLength(column.name)
end

for handle, info in pairs(processList) do
  if type(info) == "table" then
    local record = {
      pid = threadId(handle),
      parent = getParent(info),
      info = info,
      values = {}
    }

    for _, column in ipairs(columns) do
      local success, value = pcall(
        column.get,
        handle,
        info
      )

      if not success then
        value = "?"
      end

      value = safeString(value)

      record.values[column.name] = value

      local length = getLength(value)

      if length > widths[column.name] then
        widths[column.name] = length
      end
    end

    records[#records + 1] = record
    pidMap[record.pid] = record
  end
end

-- =========================================================
-- СОРТИРОВКА ПРОЦЕССОВ
-- =========================================================

table.sort(records, function(a, b)
  return a.pid < b.pid
end)

-- =========================================================
-- ПОСТРОЕНИЕ ДЕРЕВА ПРОЦЕССОВ
-- =========================================================

local sorted = {}
local visited = {}

local elbow = unicode.char(0x2514)
local vertical = unicode.char(0x2502)
local horizontal = unicode.char(0x2500)
local space = " "

local function makePrefix(depth, last, ancestors)
  local prefix = ""

  for index = 1, depth - 1 do
    if ancestors[index] then
      prefix = prefix .. vertical .. "   "
    else
      prefix = prefix .. "    "
    end
  end

  if depth > 0 then
    if last then
      prefix = prefix .. elbow .. horizontal .. space
    else
      prefix = prefix .. vertical .. horizontal .. space
    end
  end

  return prefix
end

local function buildTree(parent, depth, ancestors)
  local children = {}

  for _, record in ipairs(records) do
    if record.parent == parent then
      children[#children + 1] = record
    end
  end

  for index, record in ipairs(children) do
    if not visited[record] then
      visited[record] = true

      local last = index == #children

      local prefix = makePrefix(
        depth,
        last,
        ancestors
      )

      local command = record.values["КОМАНДА"]

      record.values["КОМАНДА"] = prefix .. command

      local length = getLength(record.values["КОМАНДА"])

      if length > widths["КОМАНДА"] then
        widths["КОМАНДА"] = length
      end

      sorted[#sorted + 1] = record

      local nextAncestors = {}

      for i = 1, depth do
        nextAncestors[i] = ancestors[i]
      end

      nextAncestors[depth + 1] = not last

      buildTree(
        record.pid,
        depth + 1,
        nextAncestors
      )
    end
  end
end

-- Корневые процессы.
buildTree("-", 0, {})

-- Добавление процессов с отсутствующим родителем
-- или нарушенной иерархией.
for _, record in ipairs(records) do
  if not visited[record] then
    visited[record] = true

    sorted[#sorted + 1] = record

    buildTree(record.pid, 1, {})
  end
end

-- =========================================================
-- ФОРМИРОВАНИЕ ТАБЛИЦЫ
-- =========================================================

local function padRight(value, width)
  local length = getLength(value)

  if length >= width then
    return value
  end

  return value .. space:rep(width - length)
end

-- =========================================================
-- ВЫВОД ЗАГОЛОВКА
-- =========================================================

for index, column in ipairs(columns) do
  if index > 1 then
    io.write("   ")
  end

  io.write(
    padRight(
      column.name,
      widths[column.name]
    )
  )
end

io.write("\n")

-- =========================================================
-- ВЫВОД ПРОЦЕССОВ
-- =========================================================

for _, record in ipairs(sorted) do
  for index, column in ipairs(columns) do
    if index > 1 then
      io.write("   ")
    end

    io.write(
      padRight(
        record.values[column.name],
        widths[column.name]
      )
    )
  end

  io.write("\n")
end

-- =========================================================
-- СТАТИСТИКА
-- =========================================================

io.write("\n")
io.write(
  "Всего процессов: ",
  tostring(#records),
  "\n"
)

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
