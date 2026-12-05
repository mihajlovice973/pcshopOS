
-- =========================================================
-- pcshopOS: HEAD — ПРОСМОТР НАЧАЛА ФАЙЛА
-- =========================================================
-- Назначение:
--   Выводит первые строки или байты файла.
--
-- Использование:
--   head [параметры] [файл...]
--
-- Возможности:
--   Вывод первых N строк.
--   Вывод первых N байтов.
--   Поддержка отрицательных значений.
--   Чтение нескольких файлов.
--   Чтение стандартного ввода.
--   Управление заголовками файлов.
--
-- =========================================================

local shell = require("shell")

local VERSION = "1.1.0"
local DEFAULT_COUNT = 10
local READ_BUFFER_SIZE = 4096

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "head: ошибка: ",
    tostring(message),
    "\n"
  )
end

local function showHelp()
  io.write([[
Использование:
  head [параметры] [файл...]

Назначение:
  Выводит начало файлов или стандартного ввода.

Параметры:
  --lines=N       Вывести первые N строк.
  --bytes=N       Вывести первые N байтов.
  -q, --quiet     Не выводить заголовки файлов.
  -v, --verbose   Всегда выводить заголовки файлов.
  -h, --help      Показать справку.
  --version       Показать версию.

Отрицательные значения:
  --lines=-N      Вывести всё, кроме последних N строк.
  --bytes=-N      Вывести всё, кроме последних N байтов.

Если файл не указан:
  Данные читаются из стандартного ввода.

Примеры:
  head /home/readme.txt
  head --lines=20 /home/readme.txt
  head --bytes=512 /home/data.bin
  head --lines=-5 /home/log.txt
  head -q file1.txt file2.txt
  cat /home/data.txt | head --lines=15
]])
end

local function writeOutput(data)
  if not data or data == "" then
    return true
  end

  local success, reason = pcall(
    io.stdout.write,
    io.stdout,
    data
  )

  if not success then
    return false, reason
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

local errorCode = 0

local function popOption(name, convert)
  local value = options[name]
  options[name] = nil

  if value == nil or value == false then
    return nil
  end

  if convert then
    local number = tonumber(value)

    if not number or number ~= math.floor(number) then
      writeError(
        "параметр --" .. name ..
        " должен содержать целое число."
      )

      errorCode = 1
      return nil
    end

    return number
  end

  return value
end

local bytes = popOption("bytes", true)
local lines = popOption("lines", true)

local quiet = popOption("q")
  or popOption("quiet")
  or popOption("silent")

local verbose = popOption("v")
  or popOption("verbose")

local help = popOption("help")
local shortHelp = popOption("h")
local version = popOption("version")

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if help or shortHelp then
  showHelp()
  return 0
end

if version then
  io.write("head для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local invalidOption = next(options)

if invalidOption then
  writeError("неизвестный параметр: " .. tostring(invalidOption))
  io.write("Используйте head --help для просмотра справки.\n")
  return 1
end

if errorCode ~= 0 then
  io.write("Используйте head --help для просмотра справки.\n")
  return errorCode
end

if bytes ~= nil and lines ~= nil then
  writeError("нельзя одновременно использовать --bytes и --lines.")
  return 1
end

-- По умолчанию выводятся первые десять строк.
if bytes == nil and lines == nil then
  lines = DEFAULT_COUNT
end

-- Тихий режим имеет приоритет над подробным.
if quiet then
  verbose = false
end

if #args == 0 then
  args = {"-"}
end

-- =========================================================
-- ВЫВОД ПЕРВЫХ N СТРОК
-- =========================================================

local function processLines(file, count)
  local remaining = math.abs(count)
  local buffer = count < 0 and {} or nil

  while true do
    local success, line = pcall(
      file.read,
      file,
      "*L"
    )

    if not success then
      return false, line
    end

    if line == nil then
      break
    end

    if count >= 0 then
      local outputSuccess, reason = writeOutput(line)

      if not outputSuccess then
        return false, reason
      end

      remaining = remaining - 1

      if remaining <= 0 then
        break
      end
    else
      -- Храним последние N строк.
      buffer[#buffer + 1] = line

      if #buffer > remaining then
        local outputSuccess, reason = writeOutput(
          table.remove(buffer, 1)
        )

        if not outputSuccess then
          return false, reason
        end
      end
    end
  end

  return true
end

-- =========================================================
-- ВЫВОД ПЕРВЫХ N БАЙТОВ
-- =========================================================

local function processBytes(file, count)
  local remaining = math.abs(count)
  local buffer = count < 0 and "" or nil

  while true do
    local success, data = pcall(
      file.read,
      file,
      READ_BUFFER_SIZE
    )

    if not success then
      return false, data
    end

    if data == nil or data == "" then
      break
    end

    if count >= 0 then
      if #data > remaining then
        data = data:sub(1, remaining)
      end

      local outputSuccess, reason = writeOutput(data)

      if not outputSuccess then
        return false, reason
      end

      remaining = remaining - #data

      if remaining <= 0 then
        break
      end
    else
      -- Сохраняем последние N байтов.
      buffer = buffer .. data

      if #buffer > remaining then
        local excess = #buffer - remaining
        local outputData = buffer:sub(1, excess)

        buffer = buffer:sub(excess + 1)

        local outputSuccess, reason = writeOutput(outputData)

        if not outputSuccess then
          return false, reason
        end
      end
    end
  end

  return true
end

-- =========================================================
-- ОБРАБОТКА ОДНОГО ФАЙЛА
-- =========================================================

local function processFile(file, name)
  if verbose or #args > 1 then
    local success, reason = writeOutput(
      "==> " .. name .. " <==\n"
    )

    if not success then
      return false, reason
    end
  end

  if bytes ~= nil then
    return processBytes(file, bytes)
  end

  return processLines(file, lines)
end

-- =========================================================
-- ОБРАБОТКА ВСЕХ ФАЙЛОВ
-- =========================================================

for index = 1, #args do
  local argument = args[index]
  local file
  local shouldClose = false
  local name = argument

  if argument == "-" then
    file = io.stdin
    name = "стандартный ввод"
  else
    local openSuccess, openedFile, reason = pcall(
      io.open,
      argument,
      "r"
    )

    if not openSuccess then
      writeError(
        "не удалось открыть '" ..
        argument .. "': " ..
        tostring(openedFile)
      )

      errorCode = 1
    elseif not openedFile then
      writeError(
        "не удалось открыть '" ..
        argument .. "': " ..
        tostring(reason)
      )

      errorCode = 1
    else
      file = openedFile
      shouldClose = true
    end
  end

  if file then
    local success, reason = processFile(file, name)

    if shouldClose then
      local closeSuccess, closeError = pcall(
        file.close,
        file
      )

      if not closeSuccess then
        writeError(
          "ошибка закрытия '" ..
          argument .. "': " ..
          tostring(closeError)
        )

        errorCode = 1
      end
    end

    if not success then
      writeError(
        "ошибка чтения '" ..
        name .. "': " ..
        tostring(reason)
      )

      errorCode = 1
    end
  end
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

return errorCode
