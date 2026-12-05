
-- =========================================================
-- pcshopOS: MKDIR — СОЗДАНИЕ КАТАЛОГОВ
-- =========================================================
-- Использование:
--   mkdir [ПАРАМЕТРЫ] <каталог...>
--
-- Параметры:
--   -p              Создавать родительские каталоги.
--   -v              Выводить информацию о создании.
--   -h, --help      Показать справку.
--   --version       Показать версию.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("mkdir: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  mkdir [ПАРАМЕТРЫ] <каталог...>

Назначение:
  Создаёт один или несколько каталогов.

Параметры:
  -p              Создавать родительские каталоги.
  -v              Выводить информацию о создании.
  -h, --help      Показать эту справку.
  --version       Показать версию команды.

Примеры:
  mkdir /home/store
  mkdir /home/store/products /home/store/users
  mkdir -p /home/store/data/products
  mkdir -v /tmp/cache
]])
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.h or options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("mkdir для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local recursive = options.p
local verbose = options.v

for name in pairs(options) do
  if name ~= "p" and name ~= "v" then
    writeError("неизвестный параметр: --" .. tostring(name))
    return 1
  end
end

if #args == 0 then
  writeError("не указан каталог для создания.")
  showHelp()
  return 1
end

-- =========================================================
-- СОЗДАНИЕ ОДНОГО КАТАЛОГА
-- =========================================================

local function createDirectory(path)
  if fs.exists(path) then
    if fs.isDirectory(path) then
      if recursive then
        return true
      end

      return false, "каталог уже существует."
    end

    return false, "файл с таким именем уже существует."
  end

  -- Создание родительских каталогов.
  if recursive then
    local parent = fs.path(path)

    if parent and parent ~= path and parent ~= "" then
      if not fs.exists(parent) then
        local success, reason = createDirectory(parent)

        if not success then
          return false, reason
        end
      elseif not fs.isDirectory(parent) then
        return false, "родительский путь не является каталогом: " .. parent
      end
    end
  end

  local success, result, reason = pcall(
    fs.makeDirectory,
    path
  )

  if not success then
    return false, result
  end

  if not result then
    if not reason then
      if fs.exists(path) then
        reason = "объект с таким именем уже существует."
      else
        reason = "неизвестная ошибка файловой системы."
      end
    end

    return false, reason
  end

  if verbose then
    io.write("Создан каталог: ", path, "\n")
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА СПИСКА КАТАЛОГОВ
-- =========================================================

local exitCode = 0

for i = 1, #args do
  local originalPath = args[i]
  local path = shell.resolve(originalPath)

  if not path or path == "" then
    writeError("некорректный путь: " .. tostring(originalPath))
    exitCode = 1
  else
    local success, reason = createDirectory(path)

    if not success then
      writeError(
        "не удалось создать каталог '"
          .. tostring(originalPath)
          .. "': "
          .. tostring(reason)
      )

      exitCode = 1
    end
  end
end

return exitCode
