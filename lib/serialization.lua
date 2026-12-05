
local serialization = {}

-- =========================================================
-- Внутренние функции
-- =========================================================

-- Поддержка отложенно загружаемых таблиц.
--
-- Некоторые таблицы OpenOS могут содержать метаметод __pairs.
-- Используем его, если он присутствует.
--
-- Это также важно при пересечении границ C-функций,
-- например при чтении файлов, которое может вызвать yield.

local function local_pairs(tbl)
  local mt = getmetatable(tbl)
  return (mt and mt.__pairs or pairs)(tbl)
end

-- =========================================================
-- Ключевые слова Lua
-- =========================================================

-- Ключевые слова нельзя использовать как обычные
-- идентификаторы при записи ключей таблицы.

local keywords = {
  ["and"] = true,
  ["break"] = true,
  ["do"] = true,
  ["else"] = true,
  ["elseif"] = true,
  ["end"] = true,
  ["false"] = true,
  ["for"] = true,
  ["function"] = true,
  ["goto"] = true,
  ["if"] = true,
  ["in"] = true,
  ["local"] = true,
  ["nil"] = true,
  ["not"] = true,
  ["or"] = true,
  ["repeat"] = true,
  ["return"] = true,
  ["then"] = true,
  ["true"] = true,
  ["until"] = true,
  ["while"] = true
}

-- Шаблон допустимого имени переменной Lua.
local identifier_pattern = "^[%a_][%w_]*$"

-- =========================================================
-- Сериализация
-- =========================================================

-- Преобразует Lua-значение в строку.
--
-- pretty:
--   false / nil — компактная сериализация;
--   true        — форматирование для чтения;
--   number      — форматирование с ограничением строк.
--
-- Внимание:
-- Форматирование pretty может выводить значения,
-- которые невозможно восстановить через unserialize.

function serialization.serialize(value, pretty)
  local seen_tables = {}
  local result_pack = {}

  -- Рекурсивная обработка значений.
  local function recurse(current_value, depth)
    local value_type = type(current_value)

    -- -----------------------------------------------------
    -- Числа
    -- -----------------------------------------------------

    if value_type == "number" then

      -- NaN.
      if current_value ~= current_value then
        table.insert(result_pack, "0/0")

      -- Положительная бесконечность.
      elseif current_value == math.huge then
        table.insert(result_pack, "math.huge")

      -- Отрицательная бесконечность.
      elseif current_value == -math.huge then
        table.insert(result_pack, "-math.huge")

      else
        table.insert(
          result_pack,
          tostring(current_value)
        )
      end

    -- -----------------------------------------------------
    -- Строки
    -- -----------------------------------------------------

    elseif value_type == "string" then

      table.insert(
        result_pack,
        string.format("%q", current_value):gsub("\\\n", "\\n")
      )

    -- -----------------------------------------------------
    -- Простые значения и режим pretty
    -- -----------------------------------------------------

    elseif
      value_type == "nil"
      or value_type == "boolean"
      or (
        pretty
        and (
          value_type ~= "table"
          or (getmetatable(current_value) or {}).__tostring
        )
      )
    then

      table.insert(
        result_pack,
        tostring(current_value)
      )

    -- -----------------------------------------------------
    -- Таблицы
    -- -----------------------------------------------------

    elseif value_type == "table" then

      -- Обнаружение циклических ссылок.
      if seen_tables[current_value] then

        if pretty then
          table.insert(result_pack, "recursion")
          return
        else
          error("tables with cycles are not supported")
        end
      end

      seen_tables[current_value] = true

      local iterator_data

      -- ---------------------------------------------------
      -- Подготовка обхода таблицы
      -- ---------------------------------------------------

      if pretty then

        local numeric_keys = {}
        local string_keys = {}
        local other_keys = {}

        -- Разделяем ключи по типам.
        for key in local_pairs(current_value) do
          local key_type = type(key)

          if key_type == "number" then
            table.insert(numeric_keys, key)

          elseif key_type == "string" then
            table.insert(string_keys, key)

          else
            table.insert(other_keys, key)
          end
        end

        -- Сортируем числовые и строковые ключи.
        table.sort(numeric_keys)
        table.sort(string_keys)

        -- Сначала числовые ключи,
        -- затем строковые, затем остальные.
        for _, key in ipairs(string_keys) do
          table.insert(numeric_keys, key)
        end

        for _, key in ipairs(other_keys) do
          table.insert(numeric_keys, key)
        end

        -- Создаём итератор для отсортированных ключей.
        local index = 0

        iterator_data = table.pack(function()
          index = index + 1

          local key = numeric_keys[index]

          if key ~= nil then
            return key, current_value[key]
          end

          return nil
        end)

      else

        -- В компактном режиме используем обычный
        -- порядок обхода таблицы.
        iterator_data = table.pack(
          local_pairs(current_value)
        )
      end

      -- ---------------------------------------------------
      -- Формирование таблицы
      -- ---------------------------------------------------

      local array_index = 1
      local first = true

      table.insert(result_pack, "{")

      for key, entry_value in table.unpack(iterator_data) do

        if not first then
          table.insert(result_pack, ",")

          if pretty then
            table.insert(
              result_pack,
              "\n" .. string.rep(" ", depth)
            )
          end
        end

        first = false

        local key_type = type(key)

        -- Последовательные числовые ключи
        -- записываются без квадратных скобок.
        if key_type == "number" and key == array_index then

          array_index = array_index + 1

          recurse(entry_value, depth + 1)

        else

          -- Проверяем, можно ли использовать
          -- строковый ключ без квадратных скобок.
          if
            key_type == "string"
            and not keywords[key]
            and string.match(key, identifier_pattern)
          then

            table.insert(result_pack, key)

          else

            table.insert(result_pack, "[")

            recurse(key, depth + 1)

            table.insert(result_pack, "]")
          end

          table.insert(result_pack, "=")

          recurse(entry_value, depth + 1)
        end
      end

      -- Разрешаем повторную запись той же таблицы,
      -- если она встречается в другой части структуры.
      seen_tables[current_value] = nil

      table.insert(result_pack, "}")

    -- -----------------------------------------------------
    -- Неподдерживаемые типы
    -- -----------------------------------------------------

    else

      error("unsupported type: " .. value_type)
    end
  end

  -- Начинаем сериализацию.
  recurse(value, 1)

  local result = table.concat(result_pack)

  -- =======================================================
  -- Ограничение количества строк pretty-формата
  -- =======================================================

  if pretty then

    local limit =
      type(pretty) == "number" and pretty or 10

    local truncate = 0

    while limit > 0 and truncate do
      truncate = string.find(
        result,
        "\n",
        truncate + 1,
        true
      )

      limit = limit - 1
    end

    if truncate then
      return result:sub(1, truncate) .. "..."
    end
  end

  return result
end

-- =========================================================
-- Десериализация
-- =========================================================

-- Восстанавливает Lua-значение из сериализованной строки.
--
-- Возвращает:
--   value       — восстановленное значение;
--   nil, reason — ошибка разбора или выполнения.

function serialization.unserialize(data)
  checkArg(1, data, "string")

  -- Загружаем выражение в ограниченное окружение.
  --
  -- Доступна только math.huge, необходимая
  -- для восстановления положительной бесконечности.
  --
  -- Остальные глобальные функции и библиотеки
  -- недоступны сериализованному выражению.

  local result, reason = load(
    "return " .. data,
    "=data",
    nil,
    {
      math = {
        huge = math.huge
      }
    }
  )

  if not result then
    return nil, reason
  end

  -- Выполняем загруженное выражение безопасно
  -- относительно ошибок выполнения.
  local ok, output = pcall(result)

  if not ok then
    return nil, output
  end

  return output
end

-- =========================================================
-- Экспорт библиотеки
-- =========================================================

return serialization
