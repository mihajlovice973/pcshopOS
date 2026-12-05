
--[[
  pcshopOS
  Внутренняя библиотека обработки таблиц.

  Возможности:
  - Работа с диапазонами индексов.
  - Создание представлений таблиц.
  - Поиск последовательностей.
  - Сравнение элементов таблиц.
  - Объединение таблиц.

  Используется системными библиотеками pcshopOS.

  Совместимость: OpenComputers / Lua 5.2
]]

local lib = {}

lib.internal = {}

local type = type
local ipairs = ipairs
local tostring = tostring

-- =========================================================
-- Корректировка диапазона индексов
-- =========================================================

-- Преобразует отрицательные индексы в положительные.
--
-- f — начальный индекс.
-- l — конечный индекс.
-- s — размер последовательности.
--
-- Отрицательные индексы отсчитываются с конца.
--
-- Пример:
-- range_adjust(-2, -1, 10)
-- Результат: 9, 10

function lib.internal.range_adjust(f, l, s)
  checkArg(1, f, "number", "nil")
  checkArg(2, l, "number", "nil")
  checkArg(3, s, "number")

  if f == nil then
    f = 1
  elseif f < 0 then
    f = s + f + 1
  end

  if l == nil then
    l = s
  elseif l < 0 then
    l = s + l + 1
  end

  return f, l
end

-- =========================================================
-- Представление части таблицы
-- =========================================================

-- Создает виртуальное представление диапазона таблицы.
-- Исходная таблица не копируется и не изменяется.

function lib.internal.table_view(tbl, f, l)
  return setmetatable({}, {
    __index = function(_, key)
      if type(key) ~= "number" then
        return tbl[key]
      end

      if key >= f and key <= l then
        return tbl[key]
      end

      return nil
    end,

    __len = function()
      return l
    end
  })
end

local adjust = lib.internal.range_adjust
local view = lib.internal.table_view

-- =========================================================
-- Поиск первого совпадения
-- =========================================================

-- Ищет первое совпадение в таблице.
--
-- tbl  — исходная таблица.
-- pred — функция проверки или таблица шаблонов.
-- f    — начальный индекс.
-- l    — конечный индекс.
--
-- Если pred является таблицей, каждый ее элемент
-- рассматривается как последовательность для поиска.
--
-- Возвращает:
-- начальный индекс и конечный индекс совпадения.

function lib.first(tbl, pred, f, l)
  checkArg(1, tbl, "table")
  checkArg(2, pred, "function", "table")

  -- Поддержка списка шаблонов.
  if type(pred) == "table" then
    local set = pred

    pred = function(element, index, source)
      for i = 1, #set do
        local pattern = set[i]

        if lib.begins(source, pattern, index) then
          return true, #pattern
        end
      end
    end
  end

  local size = #tbl

  f, l = adjust(f, l, size)

  local source = view(tbl, f, l)

  for i = f, l do
    local start, length = pred(source[i], i, source)

    if start then
      return i, i + (length or 1) - 1
    end
  end
end

-- =========================================================
-- Проверка начала последовательности
-- =========================================================

-- Проверяет, совпадает ли последовательность v
-- с элементами таблицы начиная с индекса f.
--
-- Возвращает true при совпадении.

function lib.begins(tbl, v, f, l)
  checkArg(1, tbl, "table")
  checkArg(2, v, "table")

  local size = #tbl
  local pattern_size = #v

  f, l = adjust(f, l, size)

  if pattern_size > (l - f + 1) then
    return nil
  end

  for i = 1, pattern_size do
    if tbl[f + i - 1] ~= v[i] then
      return nil
    end
  end

  return true
end

-- =========================================================
-- Объединение таблиц
-- =========================================================

-- Объединяет несколько таблиц в одну.
--
-- Поддерживает поле n для таблиц с явно заданной
-- длиной последовательности.
--
-- Возвращает:
-- объединенную таблицу.
--
-- При ошибке:
-- nil и сообщение об ошибке.

function lib.concat(...)
  local result = {}
  local result_size = 0

  local tables = {...}
  local explicit_length = false

  for index, tbl in ipairs(tables) do
    if type(tbl) ~= "table" then
      return nil,
        "параметр " .. tostring(index) ..
        " функции concat не является таблицей"
    end

    local size = tbl.n or #tbl

    if type(size) ~= "number"
      or size < 0
      or size % 1 ~= 0 then

      return nil,
        "неправильная длина таблицы в параметре " ..
        tostring(index)
    end

    if tbl.n ~= nil then
      explicit_length = true
    end

    for i = 1, size do
      result_size = result_size + 1
      result[result_size] = tbl[i]
    end
  end

  if explicit_length then
    result.n = result_size
  end

  return result
end

-- =========================================================
-- Дополнительные системные преобразования
-- =========================================================

-- Подключаем дополнительные преобразования
-- при обращении к библиотеке package.
--
-- Сохраняем оригинальный механизм отложенной загрузки.

require("package").delay(
  lib,
  "/lib/core/full_transforms.lua"
)

return lib
