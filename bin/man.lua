
-- =========================================================
-- pcshopOS: MAN — ПРОСМОТР СИСТЕМНЫХ РУКОВОДСТВ
-- =========================================================
-- Использование:
--   man <тема>
--
-- Переменные окружения:
--   MANPATH — список каталогов с руководствами.
--             Каталоги разделяются символом ":".
--
--   PAGER   — программа просмотра текста.
--             По умолчанию используется cat.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("man: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  man <тема>

Назначение:
  Отображает руководство по указанной команде или библиотеке.

Переменные окружения:
  MANPATH   Список каталогов с руководствами через ":".
  PAGER     Программа просмотра текста.

Примеры:
  man mkdir
  man mount
  man filesystem
  man shell

Дополнительные параметры:
  -h, --help      Показать справку.
  --version       Показать версию команды.
]])
end

-- =========================================================
-- ПОИСК РУКОВОДСТВА
-- =========================================================

local function findManual(topic)
  local manpath = os.getenv("MANPATH")

  if not manpath or manpath == "" then
    manpath = "/usr/man"
  end

  for directory in string.gmatch(manpath, "[^:]+") do
    local manualPath = fs.concat(directory, topic)
    local resolved = shell.resolve(manualPath, "man")

    if resolved and fs.exists(resolved) and not fs.isDirectory(resolved) then
      return resolved
    end
  end

  return nil
end

-- =========================================================
-- ПРОСМОТР РУКОВОДСТВА
-- =========================================================

local function displayManual(path)
  local pager = os.getenv("PAGER")

  if not pager or pager == "" then
    pager = "cat"
  end

  -- Используем shell.execute вместо os.execute:
  -- это позволяет запускать команды средствами OpenComputers.
  local success, result = pcall(
    shell.execute,
    pager,
    path
  )

  if not success then
    writeError("не удалось открыть руководство: " .. tostring(result))
    return false
  end

  if not result then
    writeError("программа просмотра завершилась с ошибкой.")
    return false
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.h or options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("man для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  writeError("неизвестный параметр: --" .. tostring(next(options)))
  return 1
end

if #args == 0 then
  writeError("не указана тема руководства.")
  io.write("Использование: man <тема>\n")
  return 1
end

-- =========================================================
-- ПОИСК И ОТОБРАЖЕНИЕ
-- =========================================================

local topic = args[1]

if topic == "" or topic == "." or topic == ".." then
  writeError("некорректное название руководства.")
  return 1
end

-- Не допускаем указание произвольного пути вместо имени темы.
if string.find(topic, "/", 1, true) then
  writeError("необходимо указать название темы, а не путь.")
  return 1
end

local path = findManual(topic)

if not path then
  io.stderr:write(
    "man: руководство для темы '",
    topic,
    "' не найдено.\n"
  )

  return 1
end

return displayManual(path) and 0 or 1
