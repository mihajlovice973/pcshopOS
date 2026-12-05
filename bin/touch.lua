
-- =========================================================
-- pcshopOS: TOUCH — СОЗДАНИЕ И ОБНОВЛЕНИЕ ФАЙЛОВ
-- =========================================================
-- Назначение:
--   Создание пустых файлов и обновление времени изменения.
--
-- Использование:
--   touch [ПАРАМЕТРЫ] ФАЙЛ...
--
-- Параметры:
--   -c, --no-create    Не создавать отсутствующие файлы.
--   -h, --help         Показать справку.
--   -V, --version      Показать версию.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local shell = require("shell")
local fs = require("filesystem")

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

local function usage()
  io.write([[
Использование: touch [ПАРАМЕТРЫ] ФАЙЛ...

Назначение:
  Создаёт пустые файлы или открывает существующие
  в режиме добавления, не изменяя их содержимое.

Параметры:
  -c, --no-create    Не создавать отсутствующие файлы.
  -h, --help         Показать эту справку.
  -V, --version      Показать версию.

Примеры:
  touch config.lua
  touch /var/log/shop.log
  touch file1.txt file2.txt file3.txt
  touch -c existing.txt

Примечание:
  Существующие файлы открываются в режиме добавления.
  Содержимое файлов не перезаписывается.
]])
end

if options.help or options.h then
  usage()
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("touch — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if #args == 0 then
  io.stderr:write(
    "touch: необходимо указать хотя бы один файл\n"
  )

  io.write("Использование: touch [ПАРАМЕТРЫ] ФАЙЛ...\n")

  return 1
end

local noCreate = options.c or options["no-create"]

-- =========================================================
-- СЛУЖЕБНЫЕ ФУНКЦИИ
-- =========================================================

local function safeCall(func, ...)
  local success, result, reason = pcall(func, ...)

  if not success then
    return nil, tostring(result)
  end

  return result, reason
end

local function reportError(path, reason)
  io.stderr:write(
    "touch: не удалось обработать файл ",
    string.format("%q", path),
    ": ",
    tostring(reason or "неизвестная ошибка"),
    "\n"
  )
end

-- =========================================================
-- ОБРАБОТКА ОДНОГО ФАЙЛА
-- =========================================================

local function touchFile(argument)

  -- Разрешаем путь.
  local path, reason = safeCall(
    shell.resolve,
    argument
  )

  if not path then
    reportError(argument, reason or "ошибка обработки пути")
    return false
  end

  -- Проверяем, не является ли объект каталогом.
  local isDirectory, directoryError = safeCall(
    fs.isDirectory,
    path
  )

  if isDirectory == nil then
    reportError(argument, directoryError)
    return false
  end

  if isDirectory then
    reportError(
      argument,
      "обработка каталогов не поддерживается"
    )

    return false
  end

  -- Получаем реальный путь.
  local real, realError = safeCall(
    fs.realPath,
    path
  )

  if not real then
    reportError(
      argument,
      realError or "не удалось определить реальный путь"
    )

    return false
  end

  -- Проверяем существование файла.
  local exists, existsError = safeCall(
    fs.exists,
    real
  )

  if exists == nil then
    reportError(argument, existsError)
    return false
  end

  -- Если включён --no-create и файл отсутствует,
  -- просто пропускаем его.
  if not exists and noCreate then
    return true
  end

  -- Открываем файл в режиме добавления.
  -- Существующее содержимое не перезаписывается.
  local file, openError = io.open(real, "a")

  if not file then
    reportError(
      argument,
      openError or "не удалось открыть файл"
    )

    return false
  end

  -- Закрываем файл и проверяем результат.
  local closeSuccess, closeError = pcall(
    file.close,
    file
  )

  if not closeSuccess or closeError == nil then
    reportError(
      argument,
      closeSuccess
        and "ошибка закрытия файла"
        or closeError
    )

    return false
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА ВСЕХ ФАЙЛОВ
-- =========================================================

local processed = 0
local failed = 0

for _, argument in ipairs(args) do

  if touchFile(argument) then
    processed = processed + 1
  else
    failed = failed + 1
  end

end

-- =========================================================
-- ИТОГОВАЯ СТАТИСТИКА
-- =========================================================

if processed > 0 then
  io.write(
    "Успешно обработано файлов: ",
    tostring(processed),
    "\n"
  )
end

if failed > 0 then
  io.stderr:write(
    "Ошибок обработки: ",
    tostring(failed),
    "\n"
  )

  return 1
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
