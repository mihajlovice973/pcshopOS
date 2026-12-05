
-- =========================================================
-- pcshopOS: SET — УПРАВЛЕНИЕ ОКРУЖЕНИЕМ
-- =========================================================
-- Назначение:
--   Просмотр и изменение переменных окружения.
--
-- Использование:
--   set
--   set ИМЯ=ЗНАЧЕНИЕ
--   set АРГУМЕНТ1 АРГУМЕНТ2 ...
--
-- Возможности:
--   - Просмотр переменных окружения.
--   - Создание и изменение переменных.
--   - Установка позиционных аргументов.
--   - Очистка предыдущих позиционных аргументов.
--
-- Совместимость:
--   OpenComputers / OpenOS API / pcshopOS.
--
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- ПРОВЕРКА СИСТЕМНЫХ ФУНКЦИЙ
-- =========================================================

if type(os.getenv) ~= "function"
  or type(os.setenv) ~= "function" then

  io.stderr:write(
    "set: функции управления окружением недоступны\n"
  )

  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ АРГУМЕНТОВ
-- =========================================================

local args = {...}

-- =========================================================
-- СПРАВКА
-- =========================================================

if args[1] == "--help" or args[1] == "-h" then

  io.write([[
pcshopOS — управление переменными окружения

Использование:
  set
  set ИМЯ=ЗНАЧЕНИЕ
  set АРГУМЕНТ1 АРГУМЕНТ2 ...

Описание:
  Без аргументов показывает переменные окружения.

  Формат ИМЯ=ЗНАЧЕНИЕ создаёт или изменяет
  переменную окружения.

  Аргументы без знака "=" устанавливаются
  как позиционные параметры.

Параметры:
  -h, --help     Показать справку.
  -V, --version  Показать версию.

Примеры:
  set
  set SHOP_NAME=pcshopOS
  set SHOP_PORT=8080
  set MODE=production
  set admin store
]])
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if args[1] == "--version" or args[1] == "-V" then
  io.write("set — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОСМОТР ПЕРЕМЕННЫХ ОКРУЖЕНИЯ
-- =========================================================

if #args == 0 then

  local success, environment = pcall(os.getenv)

  if not success or type(environment) ~= "table" then
    io.stderr:write(
      "set: не удалось получить переменные окружения\n"
    )
    return 1
  end

  -- Собираем имена переменных.
  local names = {}

  for name, value in pairs(environment) do
    if type(name) == "string"
      and type(value) == "string" then

      names[#names + 1] = name
    end
  end

  -- Сортируем переменные для удобства чтения.
  table.sort(names)

  for _, name in ipairs(names) do

    local value = environment[name]

    -- Экранируем одинарные кавычки.
    value = string.gsub(
      value,
      "'",
      [['"'"']]
    )

    io.write(
      name,
      "='",
      value,
      "'\n"
    )
  end

  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

for _, expression in ipairs(args) do
  if type(expression) ~= "string" then
    io.stderr:write(
      "set: получен некорректный аргумент\n"
    )
    return 1
  end
end

-- =========================================================
-- ИЗМЕНЕНИЕ ОКРУЖЕНИЯ
-- =========================================================

local positionalCount = 0
local positionalStarted = false

for _, expression in ipairs(args) do

  -- Ищем знак равенства.
  local separator = expression:find("=", 1, true)

  if separator then

    -- -----------------------------------------------------
    -- УСТАНОВКА ПЕРЕМЕННОЙ
    -- -----------------------------------------------------

    local name = expression:sub(1, separator - 1)
    local value = expression:sub(separator + 1)

    -- Проверяем имя переменной.
    if name == ""
      or not name:match("^[%a_][%w_]*$") then

      io.stderr:write(
        "set: недопустимое имя переменной: ",
        tostring(name),
        "\n"
      )

      return 1
    end

    local success, reason = pcall(
      os.setenv,
      name,
      value
    )

    if not success then
      io.stderr:write(
        "set: не удалось изменить переменную ",
        name,
        ": ",
        tostring(reason),
        "\n"
      )

      return 1
    end

  else

    -- -----------------------------------------------------
    -- ПОЗИЦИОННЫЕ ПАРАМЕТРЫ
    -- -----------------------------------------------------

    -- При первом позиционном аргументе
    -- очищаем предыдущие параметры.
    if not positionalStarted then

      positionalStarted = true

      local previousCount = tonumber(os.getenv("#")) or 0

      if previousCount < 0 then
        previousCount = 0
      end

      previousCount = math.floor(previousCount)

      for index = 1, previousCount do

        local success, reason = pcall(
          os.setenv,
          tostring(index),
          nil
        )

        if not success then
          io.stderr:write(
            "set: не удалось очистить параметр ",
            tostring(index),
            ": ",
            tostring(reason),
            "\n"
          )

          return 1
        end
      end
    end

    positionalCount = positionalCount + 1

    local success, reason = pcall(
      os.setenv,
      tostring(positionalCount),
      expression
    )

    if not success then
      io.stderr:write(
        "set: не удалось установить параметр ",
        tostring(positionalCount),
        ": ",
        tostring(reason),
        "\n"
      )

      return 1
    end
  end
end

-- =========================================================
-- СОХРАНЕНИЕ КОЛИЧЕСТВА ПАРАМЕТРОВ
-- =========================================================

if positionalStarted then

  local success, reason = pcall(
    os.setenv,
    "#",
    tostring(positionalCount)
  )

  if not success then
    io.stderr:write(
      "set: не удалось сохранить количество параметров: ",
      tostring(reason),
      "\n"
    )

    return 1
  end
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
