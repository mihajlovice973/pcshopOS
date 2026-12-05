
--[[
  pcshopOS — Библиотека копирования и перемещения
  ------------------------------------------------
  Общая реализация команд cp и mv.

  Возможности:
    lib.batch()  — обработка списка файлов;
    lib.recurse() — рекурсивное копирование и перемещение;
    копирование файлов и каталогов;
    обработка символических ссылок;
    сравнение файлов;
    пропуск существующих файлов;
    интерактивное подтверждение перезаписи;
    проверка точек монтирования;
    проверка доступности файловых систем.

  Используемые библиотеки:
    filesystem
    shell

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.

  Важно:
    Названия параметров и публичные функции сохранены
    для совместимости с существующими командами cp и mv.
]]

local fs = require("filesystem")
local shell = require("shell")

local lib = {}

-------------------------------------------------------------------------------
-- Вспомогательные функции
-------------------------------------------------------------------------------

-- Вывод сообщения об ошибке.
local function perr(options, format, ...)
  if not format then
    return
  end

  local message = string.format(format, ...)

  io.stderr:write(
    tostring(options.cmd or "pcshopOS")
      .. ": "
      .. message
      .. "\n"
  )

  options.exit_code = 1

  return 1
end

-- Нормализация пути.
local function normalizePath(path)
  return (path:gsub("/+", "/"))
end

-- Проверка существования файловой системы.
local function getFilesystem(path)
  local filesystem = fs.get(path)

  if not filesystem then
    return nil, "не удалось определить файловую систему"
  end

  return filesystem
end

-------------------------------------------------------------------------------
-- Проверка аргументов и путей
-------------------------------------------------------------------------------

local function contents_check(arg, options, mustExist)
  if type(arg) ~= "string" or arg == "" then
    perr(options, "невозможно создать файл с пустым именем")
    return nil, nil
  end

  local path = shell.resolve(arg)

  -- Определяем, заканчивается ли путь на "." или "..".
  -- Это используется для копирования содержимого каталога.

  local reversed = arg:reverse()

  local dots, separator = reversed:match("^(%.+)(.?)")

  local isDirectoryContents = separator
    and separator:match("^/?$") ~= nil

  local dotCount = dots and #dots or 0

  local contentsOf = isDirectoryContents
    and ({[1] = true, [2] = true})[dotCount]

  -- Проверяем существование исходного пути.
  if mustExist and not fs.exists(path) then
    perr(options, "'%s': файл или каталог не существует", arg)
    return nil, nil
  end

  -- Если путь обозначает каталог, проверяем его тип.
  if isDirectoryContents
    and (not mustExist or fs.exists(path))
    and not fs.isDirectory(path) then

    perr(options, "'%s' не является каталогом", arg)

    return nil, nil
  end

  return contentsOf, path
end

-------------------------------------------------------------------------------
-- Сравнение файлов
-------------------------------------------------------------------------------

-- Сравнивает два файла поблочно.
-- Не загружает файлы целиком в оперативную память.

local function areEqual(path1, path2)
  local file1, reason1 = fs.open(path1, "rb")

  if not file1 then
    return nil, reason1 or "не удалось открыть первый файл"
  end

  local file2, reason2 = fs.open(path2, "rb")

  if not file2 then
    file1:close()

    return nil, reason2 or "не удалось открыть второй файл"
  end

  local equal = true
  local reason

  local chunkSize = 4096

  while true do
    local data1, error1 = file1:read(chunkSize)
    local data2, error2 = file2:read(chunkSize)

    if not data1 or not data2 then
      if error1 or error2 then
        equal = false
        reason = error1 or error2
      elseif data1 ~= data2 then
        equal = false
      end

      break
    end

    if data1 ~= data2 then
      equal = false
      break
    end
  end

  local close1, closeError1 = file1:close()
  local close2, closeError2 = file2:close()

  if not close1 then
    return nil, closeError1 or "ошибка закрытия первого файла"
  end

  if not close2 then
    return nil, closeError2 or "ошибка закрытия второго файла"
  end

  if reason then
    return nil, reason
  end

  return equal
end

-------------------------------------------------------------------------------
-- Вывод информации о выполняемой операции
-------------------------------------------------------------------------------

local function status(verbose, from, to)
  if verbose then
    if to then
      io.write(from .. " -> " .. to .. "\n")
    else
      io.write(from .. "\n")
    end
  end

  -- Позволяет системе обработать другие события
  -- и не блокировать выполнение надолго.
  os.sleep(0)
end

-------------------------------------------------------------------------------
-- Подтверждение перезаписи
-------------------------------------------------------------------------------

local function prompt(message)
  io.write(message .. " [Д/н] ")

  local result = io.read()

  if not result then
    return nil, "ввод закрыт"
  end

  result = result:lower():match("^%s*(.-)%s*$")

  -- Пустой ответ означает согласие.
  return result == "" or result == "д" or result == "y" or result == "yes"
end

-------------------------------------------------------------------------------
-- Получение информации о пути
-------------------------------------------------------------------------------

local function stat(path, options, allowMissing)
  local real, reason = fs.realPath(path)

  if not real and not allowMissing then
    perr(
      options,
      "невозможно прочитать '%s': %s",
      path,
      tostring(reason or "неизвестная ошибка")
    )

    return false
  end

  local isLink, linkTarget = fs.isLink(path)

  local filesystem, fsReason = getFilesystem(path)

  if not filesystem then
    perr(
      options,
      "невозможно получить файловую систему '%s': %s",
      path,
      tostring(fsReason)
    )

    return false
  end

  local exists = fs.exists(path)

  local isDirectory = real
    and fs.isDirectory(real)
    or false

  return true,
    real,
    reason,
    isLink,
    linkTarget,
    exists,
    filesystem,
    isDirectory
end

-------------------------------------------------------------------------------
-- Рекурсивное копирование и перемещение
-------------------------------------------------------------------------------

function lib.recurse(fromPath, toPath, options, origin, top)
  fromPath = normalizePath(fromPath)
  toPath = normalizePath(toPath)

  local fromPathFull = shell.resolve(fromPath)
  local toPathFull = shell.resolve(toPath)

  local mv = options.cmd == "mv"

  local verbose = options.v and (not mv or top)

  ---------------------------------------------------------------------------
  -- Проверка списка пропускаемых файлов
  ---------------------------------------------------------------------------

  if options.skip[fromPathFull] then
    status(verbose, "Пропуск " .. fromPath)
    return true
  end

  ---------------------------------------------------------------------------
  -- Завершение операции и удаление исходного файла при mv
  ---------------------------------------------------------------------------

  local function release(result, reason)
    if not result then
      return result, reason
    end

    if mv and top then
      local filesystem, fsReason = getFilesystem(fromPathFull)

      if not filesystem then
        return nil, fsReason
      end

      if filesystem.isReadOnly() then
        return nil, "исходная файловая система доступна только для чтения"
      end

      local removed, removeReason = fs.remove(fromPathFull)

      if not removed then
        return nil, removeReason or "не удалось удалить исходный файл"
      end
    end

    return result, reason
  end

  ---------------------------------------------------------------------------
  -- Информация об исходном объекте
  ---------------------------------------------------------------------------

  local ok,
    fromReal,
    _,
    fromIsLink,
    fromLinkTarget,
    fromExists,
    fromFs,
    fromIsDir = stat(
      fromPathFull,
      options,
      options.P
    )

  if not ok then
    return nil
  end

  ---------------------------------------------------------------------------
  -- Информация о целевом объекте
  ---------------------------------------------------------------------------

  local ok,
    toReal,
    _,
    toIsLink,
    _,
    toExists,
    toFs,
    toIsDir = stat(
      toPathFull,
      options
    )

  if not ok then
    return nil
  end

  ---------------------------------------------------------------------------
  -- Проверка доступности целевой файловой системы
  ---------------------------------------------------------------------------

  if toFs.isReadOnly() then
    return nil,
      "невозможно создать '" .. toPath ..
      "': файловая система доступна только для чтения"
  end

  ---------------------------------------------------------------------------
  -- Определение расположения файлов
  ---------------------------------------------------------------------------

  local samePath = fromReal ~= nil
    and fromReal == toReal

  local sameFs = fromFs == toFs

  local isMount = fromReal
    and origin[fromReal]

  ---------------------------------------------------------------------------
  -- Запрет перемещения точек монтирования
  ---------------------------------------------------------------------------

  if mv and isMount then
    return nil,
      "невозможно переместить '" ..
      fromPath .. "': это точка монтирования"
  end

  ---------------------------------------------------------------------------
  -- Обработка символических ссылок
  ---------------------------------------------------------------------------

  if fromIsLink and options.P
    and not (toExists and samePath and not toIsLink) then

    if toExists and options.n then
      return true
    end

    if toExists and options.i then
      local answer, promptError = prompt(
        "Перезаписать '" .. toPath .. "'?"
      )

      if answer == nil then
        return nil, promptError
      end

      if not answer then
        return true
      end
    end

    if toExists then
      local removed, reason = fs.remove(toPathFull)

      if not removed then
        return nil, reason or "не удалось удалить целевой объект"
      end

      status(verbose, "Удалён " .. toPath)
    end

    status(verbose, fromPath, toPath)

    return release(
      fs.link(fromLinkTarget, toPathFull)
    )
  end

  ---------------------------------------------------------------------------
  -- Обработка каталогов
  ---------------------------------------------------------------------------

  if fromIsDir then

    if not options.r then
      status(
        true,
        "Пропуск каталога '" .. fromPath .. "'"
      )

      options.exit_code = 1

      return true
    end

    if toExists and not toIsDir then
      return nil,
        "невозможно заменить файл '" .. toPath ..
        "' каталогом '" .. fromPath .. "'"
    end

    -- Не заходим в точку монтирования при использовании -x.
    if options.x and not top and isMount then
      return true
    end

    -------------------------------------------------------------------------
    -- Защита от копирования каталога внутрь самого себя
    -------------------------------------------------------------------------

    if sameFs and fromReal and toReal then
      if (toReal .. "/"):find(
        fromReal .. "/",
        1,
        true
      ) then

        return nil,
          "невозможно скопировать каталог '" ..
          fromPath ..
          "' внутрь самого себя '" ..
          toPath .. "'"
      end
    end

    -------------------------------------------------------------------------
    -- Проверка целевого каталога при перемещении
    -------------------------------------------------------------------------

    if mv and toExists then
      local iterator = fs.list(toReal)

      if not iterator then
        return nil, "невозможно прочитать целевой каталог"
      end

      if iterator() then
        return nil,
          "невозможно переместить '" ..
          fromPath ..
          "' в '" ..
          toPath ..
          "': каталог не пуст"
      end

      status(verbose, fromPath, toPath)
    end

    -------------------------------------------------------------------------
    -- Создание целевого каталога
    -------------------------------------------------------------------------

    if not toExists then
      status(verbose, fromPath, toPath)

      local created, reason = fs.makeDirectory(toPathFull)

      if not created then
        return nil,
          reason or "не удалось создать целевой каталог"
      end
    end

    -------------------------------------------------------------------------
    -- Перебор содержимого каталога
    -------------------------------------------------------------------------

    local iterator, listReason = fs.list(fromPathFull)

    if not iterator then
      return nil,
        listReason or "не удалось прочитать исходный каталог"
    end

    for file in iterator do
      local result, reason = lib.recurse(
        fromPath .. "/" .. file,
        toPath .. "/" .. file,
        options,
        origin,
        false
      )

      if not result then
        return nil, reason
      end
    end

    return release(true)
  end

  ---------------------------------------------------------------------------
  -- Обработка обычных файлов
  ---------------------------------------------------------------------------

  if fromExists then

    if toExists then

      -----------------------------------------------------------------------
      -- Проверка совпадения путей
      -----------------------------------------------------------------------

      if samePath then
        return nil,
          "'" .. fromPath ..
          "' и '" .. toPath ..
          "' являются одним и тем же файлом"
      end

      -----------------------------------------------------------------------
      -- Пропуск существующего файла
      -----------------------------------------------------------------------

      if options.n then
        return true
      end

      -----------------------------------------------------------------------
      -- Копирование только изменённых файлов
      -----------------------------------------------------------------------

      if options.u and not toIsDir then
        local equal, compareReason = areEqual(
          fromReal,
          toReal
        )

        if equal == nil then
          return nil,
            "ошибка сравнения файлов: " ..
            tostring(compareReason)
        end

        if equal then
          return true
        end
      end

      -----------------------------------------------------------------------
      -- Подтверждение перезаписи
      -----------------------------------------------------------------------

      if options.i then
        local answer, promptError = prompt(
          "Перезаписать '" .. toPath .. "'?"
        )

        if answer == nil then
          return nil, promptError
        end

        if not answer then
          return true
        end
      end

      -----------------------------------------------------------------------
      -- Проверка типа целевого объекта
      -----------------------------------------------------------------------

      if toIsDir then
        return nil,
          "невозможно заменить каталог '" ..
          toPath ..
          "' обычным файлом"
      end

      -----------------------------------------------------------------------
      -- Удаление старого файла
      -----------------------------------------------------------------------

      local removed, removeReason = fs.remove(toReal)

      if not removed then
        return nil,
          removeReason or "не удалось удалить старый файл"
      end
    end

    -------------------------------------------------------------------------
    -- Копирование файла
    -------------------------------------------------------------------------

    status(verbose, fromPath, toPath)

    local copied, copyReason = fs.copy(
      fromPathFull,
      toPathFull
    )

    if not copied then
      return nil,
        copyReason or "ошибка копирования файла"
    end

    return release(true)
  end

  ---------------------------------------------------------------------------
  -- Исходный объект не существует
  ---------------------------------------------------------------------------

  return nil,
    "'" .. fromPath .. "': файл или каталог не существует"
end

-------------------------------------------------------------------------------
-- Пакетная обработка файлов
-------------------------------------------------------------------------------

function lib.batch(args, options)
  options.exit_code = 0

  ---------------------------------------------------------------------------
  -- Нормализация параметров
  ---------------------------------------------------------------------------

  options.i = options.i and not options.f

  options.P = options.P or options.r

  options.skip = options.skip or {}

  ---------------------------------------------------------------------------
  -- Подготовка списка пропускаемых файлов
  ---------------------------------------------------------------------------

  local skips = options.skip

  options.skip = {}

  for _, skipItem in ipairs(skips) do
    options.skip[shell.resolve(skipItem)] = true
  end

  ---------------------------------------------------------------------------
  -- Получение списка точек монтирования
  ---------------------------------------------------------------------------

  local origin = {}

  for device, path in fs.mounts() do
    origin[path] = device
  end

  ---------------------------------------------------------------------------
  -- Получение целевого пути
  ---------------------------------------------------------------------------

  local toArg = table.remove(args)

  if not toArg then
    perr(options, "не указан целевой путь")
    return options.exit_code
  end

  local _, targetPath = contents_check(
    toArg,
    options
  )

  if not targetPath then
    return options.exit_code
  end

  local originalToIsDir = fs.isDirectory(targetPath)

  ---------------------------------------------------------------------------
  -- Обработка исходных файлов
  ---------------------------------------------------------------------------

  for _, fromArg in ipairs(args) do

    local contentsOf, sourcePath = contents_check(
      fromArg,
      options,
      true
    )

    if sourcePath then

      local toPath = toArg

      -----------------------------------------------------------------------
      -- Перемещение содержимого каталога
      -----------------------------------------------------------------------

      if contentsOf and options.cmd == "mv" then
        perr(
          options,
          "недопустимый путь перемещения '%s'",
          fromArg
        )

      else

        ---------------------------------------------------------------------
        -- Если цель является каталогом, добавляем имя исходного объекта
        ---------------------------------------------------------------------

        if not contentsOf and originalToIsDir then
          local fromName = fs.name(fromArg)

          if fromName then
            toPath = toPath .. "/" .. fromName
          end
        end

        ---------------------------------------------------------------------
        -- Выполнение операции
        ---------------------------------------------------------------------

        local result, reason = lib.recurse(
          fromArg,
          toPath,
          options,
          origin,
          true
        )

        if not result then
          perr(
            options,
            "%s",
            tostring(reason or "операция завершилась ошибкой")
          )
        end
      end
    end
  end

  return options.exit_code
end

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return lib
