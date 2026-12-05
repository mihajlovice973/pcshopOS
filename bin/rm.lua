
-- =========================================================
-- pcshopOS: RM — УДАЛЕНИЕ ФАЙЛОВ И КАТАЛОГОВ
-- =========================================================
-- Назначение:
--   Удаление файлов, символических ссылок и каталогов.
--
-- Использование:
--   rm [ПАРАМЕТРЫ] ФАЙЛ...
--
-- Параметры:
--   -f, --force
--       Игнорировать отсутствующие файлы и не спрашивать.
--
--   -r, -R, --recursive
--       Удалять каталоги вместе с содержимым.
--
--   -d, --dir
--       Удалять пустые каталоги.
--
--   -v, --verbose
--       Показывать удалённые объекты.
--
--   -i, --interactive
--       Спрашивать подтверждение для каждого объекта.
--
--   -I
--       Запрашивать общее подтверждение перед удалением.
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

local fs = require("filesystem")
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

local function showHelp()
  io.write([[
pcshopOS — удаление файлов и каталогов

Использование:
  rm [ПАРАМЕТРЫ] ФАЙЛ...

Параметры:
  -f, --force
      Игнорировать отсутствующие файлы и не спрашивать.

  -r, -R, --recursive
      Удалять каталоги вместе с содержимым.

  -d, --dir
      Удалять пустые каталоги.

  -v, --verbose
      Показывать удалённые объекты.

  -i, --interactive
      Запрашивать подтверждение для каждого объекта.

  -I
      Запрашивать общее подтверждение перед удалением.

  -h, --help
      Показать эту справку.

  -V, --version
      Показать версию.

Примеры:
  rm file.txt
  rm -v file.txt
  rm -f temporary.txt
  rm -r cache
  rm -rf temporary
  rm -d empty_directory
  rm -i important.txt
  rm -I cache1 cache2 cache3 cache4

Внимание:
  Параметр -r позволяет удалять каталоги
  вместе со всеми вложенными файлами.

  Перед удалением важных данных проверяйте путь.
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
  io.write("rm — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПАРАМЕТРЫ
-- =========================================================

local force =
  options.f or options.force

local recursive =
  options.r or options.R or options.recursive

local verbose =
  options.v or options.verbose

local emptyDirectories =
  options.d or options.dir

local interactive =
  options.i or options.interactive

local interactiveOnce =
  options.I

-- Принудительный режим отключает запросы.
if force then
  interactive = false
  interactiveOnce = false
end

-- Подробный вывод не используется вместе с -f.
if force then
  verbose = false
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local allowedOptions = {
  f = true,
  force = true,
  r = true,
  R = true,
  recursive = true,
  d = true,
  dir = true,
  v = true,
  verbose = true,
  i = true,
  interactive = true,
  I = true,
  h = true,
  help = true,
  V = true,
  version = true
}

for option in pairs(options) do
  if not allowedOptions[option] then
    io.stderr:write(
      "rm: неизвестный параметр: -",
      tostring(option),
      "\n"
    )
    return 1
  end
end

if #args == 0 then
  if force then
    return 0
  end

  io.stderr:write(
    "rm: не указан файл или каталог\n"
  )

  io.stderr:write(
    "Используйте 'rm --help' для получения справки.\n"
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
-- СООБЩЕНИЯ
-- =========================================================

local function showError(message, ignoreForce)
  if not force or ignoreForce then
    io.stderr:write(
      "rm: ",
      tostring(message),
      "\n"
    )
  end

  setError()
end

local function showVerbose(path)
  if verbose then
    io.write(
      "удалено: ",
      path,
      "\n"
    )
  end
end

-- =========================================================
-- ПОЛУЧЕНИЕ ПУТИ
-- =========================================================

local function resolvePath(path)
  local success, resolved = pcall(
    shell.resolve,
    path
  )

  if not success
    or type(resolved) ~= "string"
    or resolved == "" then

    return nil, "не удалось определить путь"
  end

  -- Нормализуем разделители.
  resolved = resolved:gsub("/+", "/")

  -- Убираем завершающий разделитель,
  -- кроме корневого каталога.
  if #resolved > 1 then
    resolved = resolved:gsub("/+$", "")
  end

  return resolved
end

-- =========================================================
-- ПРОВЕРКА ОБЪЕКТОВ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local function objectExists(path)

  local success, isLink = pcall(
    fs.isLink,
    path
  )

  if success and isLink then
    return true
  end

  success, isLink = pcall(
    fs.exists,
    path
  )

  if not success then
    return false, "не удалось проверить существование объекта"
  end

  return isLink
end

local function isSymbolicLink(path)
  local success, result = pcall(
    fs.isLink,
    path
  )

  if not success then
    return nil, result
  end

  return result
end

local function isDirectory(path)
  local success, result = pcall(
    fs.isDirectory,
    path
  )

  if not success then
    return nil, result
  end

  return result
end

-- =========================================================
-- ПРОВЕРКА ЗАЩИТЫ ОТ ЗАПИСИ
-- =========================================================

local function isReadOnly(path)

  local success, proxy = pcall(
    fs.get,
    path
  )

  if not success or not proxy then
    return nil, "не удалось получить доступ к объекту"
  end

  if type(proxy.isReadOnly) ~= "function" then
    return nil, "невозможно проверить доступность записи"
  end

  local checkSuccess, result = pcall(
    proxy.isReadOnly
  )

  if not checkSuccess then
    return nil, result
  end

  return result
end

-- =========================================================
-- ПРОВЕРКА ПУСТОТЫ КАТАЛОГА
-- =========================================================

local function isEmptyDirectory(path)

  local success, iterator, reason = pcall(
    fs.list,
    path
  )

  if not success then
    return nil, iterator
  end

  if not iterator then
    return nil, reason or "не удалось прочитать каталог"
  end

  local readSuccess, firstEntry = pcall(
    iterator
  )

  if not readSuccess then
    return nil, firstEntry
  end

  return firstEntry == nil
end

-- =========================================================
-- ЗАПРОС ПОДТВЕРЖДЕНИЯ
-- =========================================================

local function confirm(message)

  if force then
    return true
  end

  io.write(message, " [д/Н]: ")

  local answer = io.read()

  if type(answer) ~= "string" then
    return false
  end

  answer = answer:lower():match("^%s*(.-)%s*$")

  return answer == "д"
    or answer == "да"
    or answer == "y"
    or answer == "yes"
end

-- =========================================================
-- ПОЛУЧЕНИЕ СОДЕРЖИМОГО КАТАЛОГА
-- =========================================================

local function listDirectory(path)

  local success, iterator, reason = pcall(
    fs.list,
    path
  )

  if not success then
    return nil, iterator
  end

  if not iterator then
    return nil, reason or "не удалось прочитать каталог"
  end

  local entries = {}

  local readSuccess, readError = pcall(
    function()
      for entry in iterator do
        entries[#entries + 1] = entry
      end
    end
  )

  if not readSuccess then
    return nil, readError
  end

  return entries
end

-- =========================================================
-- УДАЛЕНИЕ ОБЪЕКТА ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local function unlink(path)

  local success, result, reason = pcall(
    fs.remove,
    path
  )

  if not success then
    return false, result
  end

  if not result then
    return false, reason or "операция удаления не выполнена"
  end

  return true
end

-- =========================================================
-- ЗАЩИТА КРИТИЧЕСКИХ ПУТЕЙ
-- =========================================================

local function isProtectedPath(path, original)

  -- Запрещаем удаление корневого каталога.
  if path == "/" then
    return true
  end

  -- Запрещаем удаление текущего и родительского
  -- каталогов через относительные обозначения.
  if original == "."
    or original == ".."
    or original == "./"
    or original == "../" then

    return true
  end

  return false
end

-- =========================================================
-- ОСНОВНАЯ ФУНКЦИЯ УДАЛЕНИЯ
-- =========================================================

local removeObject

removeObject = function(originalPath, path)

  -- -------------------------------------------------------
  -- ПРОВЕРКА ПУТИ
  -- -------------------------------------------------------

  if isProtectedPath(path, originalPath) then
    showError(
      "запрещено удалять защищённый путь: " ..
      originalPath
    )

    return false
  end

  -- -------------------------------------------------------
  -- ПРОВЕРКА СУЩЕСТВОВАНИЯ
  -- -------------------------------------------------------

  local exists, existsError = objectExists(path)

  if exists == nil then
    showError(
      "не удалось проверить '" ..
      originalPath ..
      "': " ..
      tostring(existsError)
    )

    return false
  end

  if not exists then

    if not force then
      showError(
        "не удалось удалить '" ..
        originalPath ..
        "': объект не существует"
      )
    end

    return force == true
  end

  -- -------------------------------------------------------
  -- ПРОВЕРКА СИМВОЛИЧЕСКОЙ ССЫЛКИ
  -- -------------------------------------------------------

  local link, linkError = isSymbolicLink(path)

  if link == nil then
    showError(
      "не удалось проверить символическую ссылку: " ..
      tostring(linkError)
    )

    return false
  end

  -- Символическую ссылку удаляем как отдельный объект.
  -- Её целевой объект не затрагивается.

  -- -------------------------------------------------------
  -- ПРОВЕРКА ТИПА ОБЪЕКТА
  -- -------------------------------------------------------

  local directory = false

  if not link then

    local result, dirError = isDirectory(path)

    if result == nil then
      showError(
        "не удалось определить тип объекта: " ..
        tostring(dirError)
      )

      return false
    end

    directory = result
  end

  -- -------------------------------------------------------
  -- ОБРАБОТКА КАТАЛОГОВ
  -- -------------------------------------------------------

  if directory then

    -- Без -r разрешено удалять только пустые каталоги
    -- при наличии параметра -d.
    if not recursive then

      if not emptyDirectories then
        showError(
          "невозможно удалить '" ..
          originalPath ..
          "': это каталог, используйте -r"
        )

        return false
      end

      local empty, emptyError = isEmptyDirectory(path)

      if empty == nil then
        showError(
          "не удалось проверить каталог '" ..
          originalPath ..
          "': " ..
          tostring(emptyError)
        )

        return false
      end

      if not empty then
        showError(
          "невозможно удалить '" ..
          originalPath ..
          "': каталог не пуст"
        )

        return false
      end

    else

      -- ---------------------------------------------------
      -- РЕКУРСИВНОЕ УДАЛЕНИЕ
      -- ---------------------------------------------------

      if interactive then
        if not confirm(
          "Перейти в каталог '" ..
          originalPath ..
          "'?"
        ) then
          return false
        end
      end

      local entries, listError = listDirectory(path)

      if not entries then
        showError(
          "не удалось прочитать каталог '" ..
          originalPath ..
          "': " ..
          tostring(listError)
        )

        return false
      end

      local allSuccess = true

      for _, entry in ipairs(entries) do

        -- fs.list может возвращать имена
        -- с завершающим разделителем.
        entry = entry:gsub("/+$", "")

        if entry ~= "" then

          local childPath

          if path == "/" then
            childPath = "/" .. entry
          else
            childPath = path .. "/" .. entry
          end

          local childOriginal =
            originalPath .. "/" .. entry

          local childSuccess = removeObject(
            childOriginal,
            childPath
          )

          if not childSuccess then
            allSuccess = false
          end
        end
      end

      -- Не удаляем родительский каталог,
      -- если внутри остались неудалённые объекты.
      if not allSuccess then
        return false
      end
    end
  end

  -- -------------------------------------------------------
  -- ПОДТВЕРЖДЕНИЕ УДАЛЕНИЯ
  -- -------------------------------------------------------

  if interactive then

    local objectType = directory
      and "каталог"
      or (link and "символическую ссылку" or "файл")

    if not confirm(
      "Удалить " ..
      objectType ..
      " '" ..
      originalPath ..
      "'?"
    ) then
      return false
    end
  end

  -- -------------------------------------------------------
  -- ПРОВЕРКА ЗАЩИТЫ ОТ ЗАПИСИ
  -- -------------------------------------------------------

  local readOnly, readOnlyError = isReadOnly(path)

  if readOnly == nil then
    showError(
      "не удалось проверить права доступа к '" ..
      originalPath ..
      "': " ..
      tostring(readOnlyError)
    )

    return false
  end

  if readOnly then
    showError(
      "невозможно удалить '" ..
      originalPath ..
      "': объект доступен только для чтения"
    )

    return false
  end

  -- -------------------------------------------------------
  -- УДАЛЕНИЕ
  -- -------------------------------------------------------

  local success, reason = unlink(path)

  if not success then
    showError(
      "не удалось удалить '" ..
      originalPath ..
      "': " ..
      tostring(reason)
    )

    return false
  end

  showVerbose(originalPath)

  return true
end

-- =========================================================
-- ОБЩЕЕ ПОДТВЕРЖДЕНИЕ
-- =========================================================

if interactiveOnce then

  local requiresConfirmation =
    #args > 3 or recursive

  if requiresConfirmation then

    if not confirm(
      "Удалить указанные объекты (" ..
      tostring(#args) ..
      ")?"
    ) then
      return 0
    end
  end
end

-- =========================================================
-- ОБРАБОТКА ПЕРЕДАННЫХ ПУТЕЙ
-- =========================================================

for _, originalPath in ipairs(args) do

  if type(originalPath) ~= "string"
    or originalPath == "" then

    showError("получен пустой или некорректный путь")

  else

    local path, reason = resolvePath(originalPath)

    if not path then

      showError(
        "не удалось определить путь '" ..
        originalPath ..
        "': " ..
        tostring(reason)
      )

    else

      removeObject(originalPath, path)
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
