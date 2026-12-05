
-- =========================================================
-- pcshopOS: RMDIR — УДАЛЕНИЕ ПУСТЫХ КАТАЛОГОВ
-- =========================================================
-- Назначение:
--   Удаление пустых каталогов и их родительских каталогов.
--
-- Использование:
--   rmdir [ПАРАМЕТРЫ] КАТАЛОГ...
--
-- Параметры:
--   -q, --ignore-fail-on-non-empty
--       Не выводить ошибку, если каталог не пуст.
--
--   -p, --parents
--       Удалять также пустые родительские каталоги.
--
--   -v, --verbose
--       Показывать каждый обрабатываемый каталог.
--
--   -h, --help
--       Показать справку.
--
--   -V, --version
--       Показать версию.
--
-- Совместимость:
--   OpenComputers / OpenOS API / pcshopOS.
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

local function showHelp()
  io.write([[
pcshopOS — удаление пустых каталогов

Использование:
  rmdir [ПАРАМЕТРЫ] КАТАЛОГ...

Параметры:
  -q, --ignore-fail-on-non-empty
      Не выводить ошибку, если каталог не пуст.

  -p, --parents
      Удалять пустые родительские каталоги.

  -v, --verbose
      Показывать каждый обрабатываемый каталог.

  -h, --help
      Показать эту справку.

  -V, --version
      Показать версию.

Примеры:
  rmdir temp
  rmdir -v cache
  rmdir -p a/b/c
  rmdir -q temporary

Описание:
  Удаляет только пустые каталоги.
  Файлы и непустые каталоги не удаляются.

Внимание:
  Символические ссылки не рассматриваются
  как обычные каталоги.
]])
end

if options.help or options.h then
  showHelp()
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.version or options.V then
  io.write("rmdir — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ОБРАБОТКА ПАРАМЕТРОВ
-- =========================================================

local ignoreNonEmpty =
  options.q or options["ignore-fail-on-non-empty"]

local removeParents =
  options.p or options.parents

local verbose =
  options.v or options.verbose

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local unknownOption = next(options)

if unknownOption then
  io.stderr:write(
    "rmdir: неизвестный параметр: -",
    tostring(unknownOption),
    "\n"
  )
  io.stderr:write(
    "Используйте 'rmdir --help' для получения справки.\n"
  )
  return 1
end

if #args == 0 then
  io.stderr:write(
    "rmdir: необходимо указать хотя бы один каталог\n"
  )
  return 1
end

-- =========================================================
-- СОСТОЯНИЕ КОМАНДЫ
-- =========================================================

local exitCode = 0

local function setError()
  exitCode = 1
end

-- =========================================================
-- ВЫВОД СООБЩЕНИЙ
-- =========================================================

local function showError(message)
  io.stderr:write(
    "rmdir: ",
    tostring(message),
    "\n"
  )

  setError()
end

local function showVerbose(path)
  if verbose then
    io.write(
      "rmdir: удаление каталога: ",
      path,
      "\n"
    )
  end
end

-- =========================================================
-- НОРМАЛИЗАЦИЯ ПУТИ
-- =========================================================

local function normalizePath(path)
  -- Заменяем повторяющиеся разделители.
  path = path:gsub("/+", "/")

  -- Убираем завершающий разделитель,
  -- кроме корневого каталога.
  if #path > 1 then
    path = path:gsub("/+$", "")
  end

  return path
end

-- =========================================================
-- ПОЛУЧЕНИЕ СПИСКА РОДИТЕЛЬСКИХ КАТАЛОГОВ
-- =========================================================

local function getDirectoryChain(path)
  local resolved = shell.resolve(path)

  if type(resolved) ~= "string" or resolved == "" then
    return nil, "не удалось определить путь"
  end

  resolved = normalizePath(resolved)

  -- Корневой каталог удалять запрещено.
  if resolved == "/" then
    return nil, "нельзя удалить корневой каталог"
  end

  local components = {}

  for component in resolved:gmatch("[^/]+") do
    components[#components + 1] = component
  end

  local chain = {}
  local current = "/"

  for _, component in ipairs(components) do

    if current == "/" then
      current = current .. component
    else
      current = current .. "/" .. component
    end

    chain[#chain + 1] = current
  end

  -- Сначала удаляем конечный каталог,
  -- затем постепенно поднимаемся вверх.
  local result = {}

  for index = #chain, 1, -1 do
    result[#result + 1] = chain[index]
  end

  return result
end

-- =========================================================
-- УДАЛЕНИЕ ОДНОГО КАТАЛОГА
-- =========================================================

local function removeDirectory(path, originalPath)

  -- Запрещаем удаление текущего каталога
  -- и родительского каталога.
  if path == "." or path == ".." then
    showError(
      "невозможно удалить каталог '" ..
      tostring(originalPath) ..
      "': недопустимый путь"
    )
    return false
  end

  -- Защита корневого каталога.
  if path == "/" then
    showError(
      "невозможно удалить корневой каталог"
    )
    return false
  end

  showVerbose(path)

  -- Проверяем существование.
  if not fs.exists(path) then
    showError(
      "не удалось удалить '" ..
      tostring(originalPath) ..
      "': каталог не существует"
    )
    return false
  end

  -- Символические ссылки запрещено удалять
  -- как обычные каталоги.
  if fs.isLink(path) then
    showError(
      "не удалось удалить '" ..
      tostring(originalPath) ..
      "': путь является символической ссылкой"
    )
    return false
  end

  -- Проверяем тип объекта.
  if not fs.isDirectory(path) then
    showError(
      "не удалось удалить '" ..
      tostring(originalPath) ..
      "': объект не является каталогом"
    )
    return false
  end

  -- Получаем содержимое каталога.
  local iterator, reason = fs.list(path)

  if not iterator then
    showError(
      "не удалось прочитать каталог '" ..
      tostring(originalPath) ..
      "': " ..
      tostring(reason or "неизвестная ошибка")
    )
    return false
  end

  -- Проверяем наличие хотя бы одного элемента.
  local firstEntry = iterator()

  if firstEntry ~= nil then

    if not ignoreNonEmpty then
      showError(
        "не удалось удалить '" ..
        tostring(originalPath) ..
        "': каталог не пуст"
      )
    else
      -- Ошибка игнорируется только для непустого каталога.
      -- Код завершения при этом не меняется.
    end

    return false
  end

  -- Удаляем пустой каталог.
  local success, removeReason = fs.remove(path)

  if not success then
    showError(
      "не удалось удалить '" ..
      tostring(originalPath) ..
      "': " ..
      tostring(removeReason or "ошибка файловой системы")
    )
    return false
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА ВСЕХ ПЕРЕДАННЫХ КАТАЛОГОВ
-- =========================================================

for _, originalPath in ipairs(args) do

  if type(originalPath) ~= "string"
    or originalPath == "" then

    showError("получен пустой или некорректный путь")

  else

    local path = normalizePath(originalPath)

    -- -----------------------------------------------------
    -- РЕЖИМ УДАЛЕНИЯ РОДИТЕЛЬСКИХ КАТАЛОГОВ
    -- -----------------------------------------------------

    if removeParents then

      local chain, reason = getDirectoryChain(path)

      if not chain then

        showError(
          "не удалось обработать '" ..
          originalPath ..
          "': " ..
          tostring(reason)
        )

      else

        for _, directory in ipairs(chain) do

          -- При ошибке останавливаем обработку
          -- родительской цепочки текущего пути.
          if not removeDirectory(directory, originalPath) then
            break
          end
        end
      end

    -- -----------------------------------------------------
    -- ОБЫЧНОЕ УДАЛЕНИЕ
    -- -----------------------------------------------------

    else

      local resolved = shell.resolve(path)

      if type(resolved) ~= "string" or resolved == "" then

        showError(
          "не удалось определить путь: " ..
          originalPath
        )

      else

        removeDirectory(
          normalizePath(resolved),
          originalPath
        )
      end
    end
  end
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

return exitCode

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
