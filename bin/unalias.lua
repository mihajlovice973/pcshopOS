
-- =========================================================
-- pcshopOS: UNALIAS — УДАЛЕНИЕ ПСЕВДОНИМОВ
-- =========================================================
-- Назначение:
--   Удаление псевдонимов команд текущей оболочки.
--
-- Использование:
--   unalias ИМЯ
--   unalias ИМЯ1 ИМЯ2 ИМЯ3
--
-- Параметры:
--   -h, --help     Показать справку.
--   -V, --version  Показать версию.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local shell = require("shell")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.h or options.help then
  io.write("Использование: unalias ИМЯ [ИМЯ2 ...]\n\n")

  io.write("Назначение:\n")
  io.write("  Удаляет псевдонимы команд текущей оболочки.\n\n")

  io.write("Параметры:\n")
  io.write("  -h, --help     Показать справку.\n")
  io.write("  -V, --version  Показать версию.\n\n")

  io.write("Примеры:\n")
  io.write("  unalias ll\n")
  io.write("  unalias ll cls update\n")

  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("unalias — pcshopOS v" .. VERSION .. "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if #args == 0 then
  io.stderr:write(
    "unalias: необходимо указать хотя бы один псевдоним\n"
  )

  io.write("Использование: unalias ИМЯ [ИМЯ2 ...]\n")

  return 2
end

-- =========================================================
-- УДАЛЕНИЕ ПСЕВДОНИМОВ
-- =========================================================

local removed = 0
local failed = 0

for _, name in ipairs(args) do

  -- Проверка имени псевдонима.
  if type(name) ~= "string"
    or name == ""
    or not name:match("^[%w_%-]+$") then

    io.stderr:write(
      "unalias: некорректное имя псевдонима: ",
      tostring(name),
      "\n"
    )

    failed = failed + 1

  else

    -- Проверяем существование псевдонима.
    local checkSuccess, alias = pcall(
      shell.getAlias,
      name
    )

    if not checkSuccess then

      io.stderr:write(
        "unalias: ошибка проверки псевдонима ",
        name,
        ": ",
        tostring(alias),
        "\n"
      )

      failed = failed + 1

    elseif not alias then

      io.stderr:write(
        "unalias: псевдоним не найден: ",
        name,
        "\n"
      )

      failed = failed + 1

    else

      -- Удаляем псевдоним.
      local removeSuccess, result = pcall(
        shell.setAlias,
        name,
        nil
      )

      if not removeSuccess then

        io.stderr:write(
          "unalias: не удалось удалить псевдоним ",
          name,
          ": ",
          tostring(result),
          "\n"
        )

        failed = failed + 1

      else

        removed = removed + 1

      end
    end
  end
end

-- =========================================================
-- ИТОГОВАЯ СТАТИСТИКА
-- =========================================================

if removed > 0 then
  io.write(
    "Удалено псевдонимов: ",
    tostring(removed),
    "\n"
  )
end

if failed > 0 then
  io.stderr:write(
    "Ошибок: ",
    tostring(failed),
    "\n"
  )

  return 1
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
