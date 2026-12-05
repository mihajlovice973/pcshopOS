
-- =========================================================
-- pcshopOS: CAT — ВЫВОД СОДЕРЖИМОГО ФАЙЛОВ
-- =========================================================
-- Назначение:
--   Чтение файлов и вывод их содержимого в терминал.
--
-- Использование:
--   cat [ПАРАМЕТРЫ] [ФАЙЛЫ...]
--
-- Параметры:
--   -          Читать данные из стандартного ввода.
--   --help     Показать справку.
--   --version  Показать версию.
--
-- =========================================================

local shell = require("shell")
local fs = require("filesystem")
local tty = require("tty")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  cat [ПАРАМЕТРЫ] [ФАЙЛЫ...]

Назначение:
  Выводит содержимое файлов в терминал.

Параметры:
  -          Читать данные из стандартного ввода.
  --help     Показать эту справку.
  --version  Показать версию.

Если файл не указан, данные читаются из стандартного
ввода.

Примеры:
  cat file.txt
  cat file1.txt file2.txt
  cat -
  cat --help
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write("cat: ошибка: ", tostring(message), "\n")
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options, reason = shell.parse(...)

if not args then
  writeError(reason or "не удалось разобрать параметры.")
  return 1
end

options = options or {}

if options.help then
  io.write(HELP)
  return 0
end

if options.version then
  io.write("cat для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  for key in pairs(options) do
    writeError("неизвестный параметр: " .. tostring(key))
  end

  io.stderr:write("Используйте cat --help для справки.\n")
  return 1
end

-- При отсутствии файлов читаем стандартный ввод.
if #args == 0 then
  args = {"-"}
end

-- =========================================================
-- НАСТРОЙКА ЧТЕНИЯ
-- =========================================================

local inputMethod = "read"
local inputParam = tty.getViewport()

-- =========================================================
-- ЧТЕНИЕ ФАЙЛОВ
-- =========================================================

local exitCode = 0

for i = 1, #args do
  local originalPath = args[i]
  local file
  local reason

  if originalPath == "-" then
    -- Стандартный ввод.
    file = io.stdin
    inputMethod = "readLine"
    inputParam = false
  else
    -- Получаем абсолютный путь.
    local resolvedOk, resolved = pcall(shell.resolve, originalPath)

    if not resolvedOk or not resolved then
      writeError(originalPath .. ": не удалось определить путь.")
      exitCode = 1
    else
      -- Проверяем, не является ли путь каталогом.
      local checkOk, isDirectory = pcall(fs.isDirectory, resolved)

      if not checkOk then
        writeError(originalPath .. ": не удалось проверить путь.")
        exitCode = 1
      elseif isDirectory then
        writeError(originalPath .. ": это каталог.")
        exitCode = 1
      else
        file, reason = fs.open(resolved, "r")

        if not file then
          writeError(originalPath .. ": " .. tostring(reason or "не удалось открыть файл."))
          exitCode = 1
        end
      end
    end
  end

  -- =======================================================
  -- ПОСЛЕДОВАТЕЛЬНОЕ ЧТЕНИЕ
  -- =======================================================

  if file then
    local method = inputMethod
    local param = inputParam

    local readOk, readError = pcall(function()
      while true do
        local chunk, readReason = file[method](file, param)

        if chunk == nil then
          if readReason then
            error(readReason)
          end

          break
        end

        if chunk == "" then
          break
        end

        io.write(chunk)
      end
    end)

    -- Не закрываем stdin: он принадлежит оболочке.
    if file ~= io.stdin then
      local closeOk, closeReason = pcall(file.close, file)

      if not closeOk then
        writeError(originalPath .. ": ошибка закрытия: " .. tostring(closeReason))
        exitCode = 1
      end
    end

    if not readOk then
      writeError(originalPath .. ": ошибка чтения: " .. tostring(readError))
      exitCode = 1
    end
  end
end

return exitCode
