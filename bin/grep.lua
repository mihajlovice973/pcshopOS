
-- =========================================================
-- pcshopOS: GREP — ПОИСК ТЕКСТА В ФАЙЛАХ
-- =========================================================
-- Основано на адаптации grep от Wobbo.
--
-- Внимание:
--   Используются шаблоны Lua, а не POSIX regex.
--
-- Возможности:
--   Поиск по одному или нескольким файлам.
--   Рекурсивный поиск в каталогах.
--   Игнорирование регистра.
--   Поиск целых слов и строк.
--   Вывод номеров строк.
--   Подсветка совпадений.
--   Вывод только совпавших файлов или строк.
--   Чтение шаблонов из файла.
--   Поддержка стандартного ввода.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")
local tty = require("tty")
local computer = require("computer")

local VERSION = "1.1.0"
local unpack = table.unpack or unpack

-- =========================================================
-- АРГУМЕНТЫ
-- =========================================================

local args, options = shell.parse(...)

local function pop(...)
  local result

  for i = 1, select("#", ...) do
    local key = select(i, ...)
    local value = options[key]

    if value ~= nil and result == nil then
      result = value
    end

    options[key] = nil
  end

  return result
end

local function writeError(message)
  io.stderr:write("grep: ", tostring(message), "\n")
end

local function printUsage(stream, message)
  stream = stream or io.stdout

  if message then
    stream:write(message, "\n")
  end

  stream:write([[
Использование:
  grep [ПАРАМЕТРЫ] ШАБЛОН [ФАЙЛ...]

Назначение:
  Поиск текста в файлах и стандартном вводе.

Параметры:
  -i, --ignore-case       Игнорировать регистр.
  -v, --invert-match      Инвертировать совпадения.
  -w, --word-regexp       Искать целые слова.
  -x, --line-regexp       Искать совпадение всей строки.
  -F, --fixed-strings     Использовать обычный текст вместо шаблона Lua.
  -n, --line-number       Показывать номера строк.
  -r, --recursive         Рекурсивно искать в каталогах.
  -c, --count             Показывать количество совпадений.
  -l, --files-with-matches Показывать только имена совпавших файлов.
  -L, --files-without-match Показывать файлы без совпадений.
  -o, --only-matching     Показывать только совпавшие части строк.
  -q, --quiet             Не выводить обычный результат.
  -s, --no-messages       Не выводить сообщения об ошибках.
  -H, --with-filename     Всегда показывать имена файлов.
  -h, --no-filename       Не показывать имена файлов.
  -t, --trim              Убирать пробелы по краям результата.
  --label=ИМЯ             Имя стандартного ввода.
  --file=ФАЙЛ             Читать шаблоны из файла.
  --max-count=N           Ограничить число совпадений в файле.
  --color                 Подсвечивать совпадения.
  -V, --version           Показать версию.
  --help                  Показать справку.

Примеры:
  grep "hello" file.txt
  grep -in "error" system.log
  grep -r "function" /home
  grep -F "hello.world" file.txt
  grep -n "warning" file1.txt file2.txt

Примечание:
  Регулярные выражения используют синтаксис Lua.
]])
end

-- =========================================================
-- ПАРАМЕТРЫ ПОИСКА
-- =========================================================

local plain = pop("F", "fixed-strings")
plain = not pop("e", "lua-regexp") and plain

local patternFile = pop("file")
local wholeWord = pop("w", "word-regexp")
local wholeLine = pop("x", "line-regexp")
local ignoreCase = pop("i", "ignore-case")

local stdinLabel = pop("label") or "(стандартный ввод)"

local suppressErrors = pop("s", "no-messages")
local invertMatch = not not pop("v", "invert-match")

local version = pop("V", "version")
local help = pop("help")

local maxMatches = tonumber(pop("max-count")) or math.huge
local printLineNumbers = pop("n", "line-number")
local recursive = pop("r", "recursive")

local filesOnly = pop("l", "files-with-matches")
local noFilesOnly = pop("L", "files-without-match") and not filesOnly

local includeFilename = pop("H", "with-filename")
local noFilename = pop("h", "no-filename")

local onlyMatching = pop("o", "only-matching")
local quiet = pop("q", "quiet", "silent")

local printCount = pop("c", "count")

local trim = pop("t", "trim")

local colorize = pop("color", "colour")
local colorMode = colorize == "always"
  or colorize == true
  or colorize == "auto"

-- =========================================================
-- СПРАВКА И ВЕРСИЯ
-- =========================================================

if help then
  printUsage()
  return 0
end

if version then
  io.write("grep для pcshopOS, версия ", VERSION, "\n")
  return 0
end

local stderr = suppressErrors and {
  write = function()
    return true
  end
} or io.stderr

local function reportError(message)
  stderr:write("grep: ", tostring(message), "\n")
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if next(options) then
  local invalid = next(options)

  printUsage(
    stderr,
    "Неизвестный параметр: " .. tostring(invalid)
  )

  return 2
end

if maxMatches < 0 or maxMatches ~= math.floor(maxMatches) then
  reportError("--max-count должен быть неотрицательным целым числом.")
  return 2
end

if filesOnly and noFilesOnly then
  noFilesOnly = false
end

if quiet then
  -- Тихий режим не выводит обычный результат.
  -- Проверка наличия совпадений остаётся активной.
end

-- =========================================================
-- ШАБЛОНЫ И ФАЙЛЫ
-- =========================================================

local patterns = {}

if patternFile then
  local path = shell.resolve(patternFile)
  local file, reason = io.open(path, "r")

  if not file then
    reportError(
      "не удалось открыть файл шаблонов '" ..
      patternFile .. "': " .. tostring(reason)
    )

    return 2
  end

  for line in file:lines() do
    patterns[#patterns + 1] = line
  end

  file:close()
else
  if args[1] then
    patterns[1] = args[1]
  end
end

local files = {}

if patternFile then
  for i = patternFile and 1 or 2, #args do
    files[#files + 1] = args[i]
  end
else
  for i = 2, #args do
    files[#files + 1] = args[i]
  end
end

if #patterns == 0 then
  printUsage(stderr, "Не указан шаблон поиска.")
  return 2
end

if #files == 0 then
  files = recursive and {"."} or {"-"}
end

if recursive and not noFilename then
  includeFilename = true
end

if noFilename then
  includeFilename = false
elseif includeFilename or #files > 1 then
  includeFilename = true
else
  includeFilename = false
end

-- =========================================================
-- ПОДГОТОВКА ШАБЛОНОВ
-- =========================================================

local function makeCaseInsensitive(pattern)
  return (pattern:gsub("(%%?)(.)", function(percent, character)
    if percent ~= "" or not character:match("%a") then
      return percent .. character
    end

    return string.format(
      "[%s%s]",
      character:lower(),
      character:upper()
    )
  end))
end

if ignoreCase and not plain then
  for i = 1, #patterns do
    patterns[i] = makeCaseInsensitive(patterns[i])
  end
end

-- =========================================================
-- ЦВЕТА ТЕРМИНАЛА
-- =========================================================

local LABEL_COLOR = 0xb000b0
local LINE_NUMBER_COLOR = 0x00ff00
local MATCH_COLOR = 0xff0000
local COLON_COLOR = 0x00ffff

local gpu
local colorEnabled = false

if colorMode and io.output().tty and tty.isAvailable() then
  local success, result = pcall(tty.gpu)

  if success and result then
    gpu = result
    colorEnabled = true
  end
end

local function write(value, color)
  if value == nil then
    return
  end

  local previousColor

  if colorEnabled and color then
    local success, result = pcall(
      gpu.getForeground
    )

    if success then
      previousColor = result
    end

    pcall(gpu.setForeground, color)
  end

  io.write(tostring(value))

  if colorEnabled and color and previousColor then
    pcall(gpu.setForeground, previousColor)
  end
end

-- =========================================================
-- ВЫВОД ЗАГОЛОВКОВ И РЕЗУЛЬТАТОВ
-- =========================================================

local function writeHeader(label)
  write(label, LABEL_COLOR)
  write("\n")
end

local function writePrefix(meta)
  if includeFilename then
    write(meta.label, LABEL_COLOR)
    write(":", COLON_COLOR)
  end

  if printLineNumbers then
    write(meta.line_num, LINE_NUMBER_COLOR)
    write(":", COLON_COLOR)
  end
end

-- =========================================================
-- РАЗРЕШЕНИЕ ПУТЕЙ
-- =========================================================

local function resolve(path)
  if path:sub(1, 1) == "/" then
    return fs.canonical(path)
  end

  return fs.canonical(
    fs.concat(shell.getWorkingDirectory(), path)
  )
end

-- =========================================================
-- РЕКУРСИВНЫЙ ПОИСК ФАЙЛОВ
-- =========================================================

local function getAllFiles(directory, result, visited)
  local resolved = shell.resolve(directory)

  if visited[resolved] then
    return true
  end

  visited[resolved] = true

  local iterator, reason = fs.list(resolved)

  if not iterator then
    reportError(
      "не удалось прочитать каталог '" ..
      directory .. "': " .. tostring(reason)
    )

    return false
  end

  for node in iterator do
    local relativePath =
      directory:gsub("/+$", "") .. "/" .. node

    local fullPath = shell.resolve(relativePath)

    if fs.isDirectory(fullPath) then
      getAllFiles(relativePath, result, visited)
    else
      result[#result + 1] = relativePath
    end
  end

  return true
end

if recursive then
  local expanded = {}
  local visited = {}

  for _, path in ipairs(files) do
    local resolved = shell.resolve(path)

    if fs.isDirectory(resolved) then
      getAllFiles(path, expanded, visited)
    else
      expanded[#expanded + 1] = path
    end
  end

  files = expanded
end

-- =========================================================
-- ЧТЕНИЕ ФАЙЛОВ
-- =========================================================

local function readFile(path, callback)
  local file
  local closeFile = false
  local label = path

  if path == "-" then
    file = io.stdin
    label = stdinLabel
  else
    local resolved = resolve(path)

    if not fs.exists(resolved) then
      reportError(
        "файл не найден: " .. path
      )

      return false, 2
    end

    if fs.isDirectory(resolved) then
      reportError(
        "это каталог, а не файл: " .. path
      )

      return false, 2
    end

    local reason

    file, reason = io.open(resolved, "r")

    if not file then
      reportError(
        "не удалось открыть '" ..
        path .. "': " .. tostring(reason)
      )

      return false, 2
    end

    closeFile = true
  end

  local success, result, extra = pcall(
    callback,
    file,
    label
  )

  if closeFile then
    local closeSuccess, closeReason = pcall(
      file.close,
      file
    )

    if not closeSuccess then
      reportError(
        "ошибка закрытия '" ..
        path .. "': " .. tostring(closeReason)
      )

      success = false
      result = closeReason
    end
  end

  if not success then
    reportError(
      "ошибка чтения '" ..
      path .. "': " .. tostring(result)
    )

    return false, 2
  end

  return true, result, extra
end

-- =========================================================
-- ПРОВЕРКА СОВПАДЕНИЙ
-- =========================================================

local function isWordCharacter(character)
  return character ~= ""
    and character:match("[%w_]") ~= nil
end

local function findMatch(line, pattern, startIndex)
  local success, first, last = pcall(
    string.find,
    line,
    pattern,
    startIndex,
    plain
  )

  if not success then
    return nil, nil, first
  end

  if not first then
    return nil, nil
  end

  if wholeWord then
    local before = line:sub(first - 1, first - 1)
    local after = line:sub(last + 1, last + 1)

    if isWordCharacter(before) or isWordCharacter(after) then
      return nil, nil
    end
  end

  if wholeLine and not (first == 1 and last == #line) then
    return nil, nil
  end

  return first, last
end

local function lineMatches(line)
  for _, pattern in ipairs(patterns) do
    local first, last, reason = findMatch(
      line,
      pattern,
      1
    )

    if reason then
      return false, reason
    end

    if first then
      return true
    end
  end

  return false
end

-- =========================================================
-- ВЫВОД СОВПАВШЕЙ СТРОКИ
-- =========================================================

local function printMatchedLine(meta)
  local line = meta.line

  if not onlyMatching then
    writePrefix(meta)

    if trim then
      line = line:gsub("^%s+", ""):gsub("%s+$", "")
    end

    write(line)
    write("\n")

    return
  end

  local printed = false

  for _, pattern in ipairs(patterns) do
    local position = 1

    while position <= #line + 1 do
      local first, last, reason = findMatch(
        line,
        pattern,
        position
      )

      if reason then
        reportError(reason)
        return
      end

      if not first then
        break
      end

      local matched = line:sub(first, last)

      if trim then
        matched = matched:gsub("^%s+", ""):gsub("%s+$", "")
      end

      if matched ~= "" then
        if not printed then
          writePrefix(meta)
          printed = true
        else
          writePrefix(meta)
        end

        write(matched, MATCH_COLOR)
        write("\n")
      end

      -- Защита от бесконечного цикла на пустых совпадениях.
      if last < first then
        position = first + 1
      else
        position = last + 1
      end
    end
  end
end

-- =========================================================
-- ОБРАБОТКА ОДНОГО ФАЙЛА
-- =========================================================

local anyHit = false
local errorCode = 1

local function processFile(file, label)
  local meta = {
    label = label,
    line_num = 0,
    hits = 0
  }

  while true do
    local success, line = pcall(
      file.read,
      file,
      "*l"
    )

    if not success then
      return false, line
    end

    if line == nil then
      break
    end

    meta.line_num = meta.line_num + 1
    meta.line = line

    local matched, reason = lineMatches(line)

    if reason then
      return false, reason
    end

    if invertMatch then
      matched = not matched
    end

    if matched then
      meta.hits = meta.hits + 1
      anyHit = true
      errorCode = 0

      if quiet then
        return true, true
      end

      if filesOnly then
        writeHeader(label)
        return true
      end

      if not printCount and not noFilesOnly then
        printMatchedLine(meta)
      end

      if maxMatches ~= math.huge
        and meta.hits >= maxMatches then
        break
      end
    end

    if computer.uptime() - processFile.lastYield > 1 then
      os.sleep(0)
      processFile.lastYield = computer.uptime()
    end
  end

  if noFilesOnly and meta.hits == 0 then
    writeHeader(label)
  elseif printCount then
    if includeFilename then
      write(label, LABEL_COLOR)
      write(":", COLON_COLOR)
    end

    write(meta.hits)
    write("\n")
  end

  return true
end

processFile.lastYield = computer.uptime()

-- =========================================================
-- ОСНОВНОЙ ЦИКЛ
-- =========================================================

for _, path in ipairs(files) do
  local success, result, quietHit = readFile(
    path,
    processFile
  )

  if not success then
    errorCode = 2
  end

  if quiet and quietHit then
    return 0
  end
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

if anyHit then
  return 0
end

return errorCode
