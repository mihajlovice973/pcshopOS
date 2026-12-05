
-- =========================================================
-- pcshopOS: LESS — ИНТЕРАКТИВНЫЙ ПРОСМОТР ТЕКСТА
-- =========================================================
-- Назначение:
--   Интерактивный просмотр текстовых файлов.
--
-- Возможности:
--   Постраничная прокрутка.
--   Перемещение по строкам.
--   Переход в начало и конец файла.
--   Поддержка Unicode.
--   Чтение стандартного ввода.
--   Отключение истории для экономии памяти.
--
-- Использование:
--   less [параметры] [файл]
--
-- Управление:
--   Q             Выход.
--   Enter / Down  Следующая строка.
--   Up            Предыдущая строка.
--   Space / PgDn  Следующая страница.
--   PgUp          Предыдущая страница.
--   Home          В начало.
--   End           В конец.
--
-- =========================================================

local keys = require("keyboard").keys
local shell = require("shell")
local unicode = require("unicode")
local term = require("term")

local VERSION = "1.1.0"
local COMMAND = "less"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    COMMAND,
    ": ошибка: ",
    tostring(message),
    "\n"
  )
end

local function showHelp()
  io.write([[
Использование:
  less [параметры] [файл]

Назначение:
  Интерактивный просмотр текстовых файлов.

Параметры:
  -h, --help      Показать справку.
  --noback        Отключить историю прокрутки.
  --version       Показать версию.

Управление:
  Q               Выход.
  Enter / Down    Следующая строка.
  Up              Предыдущая строка.
  Space / PgDn    Следующая страница.
  PgUp            Предыдущая страница.
  Home            Перейти в начало.
  End             Перейти в конец.

Примеры:
  less /home/readme.txt
  less --noback /home/log.txt
  cat /home/data.txt | less

Особенности:
  Поддержка Unicode.
  Низкое потребление оперативной памяти.
  Работа без графического интерфейса.
]])
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.help or options.h then
  showHelp()
  return 0
end

if options.version then
  io.write("less для pcshopOS, версия ", VERSION, "\n")
  return 0
end

for name in pairs(options) do
  if name ~= "noback" then
    writeError("неизвестный параметр: --" .. tostring(name))
    return 1
  end
end

if #args > 1 then
  writeError("укажите только один файл.")
  io.write("Использование: less [параметры] [файл]\n")
  return 1
end

-- =========================================================
-- ОТКРЫТИЕ ИСТОЧНИКА
-- =========================================================

local reader
local closeReader = false

if #args == 0 then
  reader = io.stdin
else
  local success, path = pcall(shell.resolve, args[1])

  if not success or type(path) ~= "string" then
    writeError("не удалось определить путь к файлу.")
    return 1
  end

  local openSuccess, file, reason = pcall(io.open, path, "r")

  if not openSuccess then
    writeError(file)
    return 1
  end

  if not file then
    writeError(reason or "не удалось открыть файл.")
    return 1
  end

  reader = file
  closeReader = true
end

local function closeInput()
  if closeReader and reader then
    pcall(reader.close, reader)
    reader = nil
  end
end

-- =========================================================
-- ОБЫЧНЫЙ ВЫВОД БЕЗ ИНТЕРАКТИВНОСТИ
-- =========================================================

if not io.output().tty then
  while true do
    local success, data = pcall(reader.read, reader, 4096)

    if not success then
      writeError(data)
      closeInput()
      return 1
    end

    if not data then
      break
    end

    local writeSuccess, reason = pcall(io.write, data)

    if not writeSuccess then
      writeError(reason)
      closeInput()
      return 1
    end
  end

  closeInput()
  return 0
end

-- =========================================================
-- ПОДГОТОВКА ТЕРМИНАЛА
-- =========================================================

local width, height = term.getViewport()

if type(width) ~= "number"
  or type(height) ~= "number"
  or width < 1
  or height < 2 then

  writeError("недостаточный размер терминала.")
  closeInput()
  return 1
end

local useScrollback = not options.noback
local scrollback = useScrollback and {} or nil

local position = 1
local eof = false

-- Строки, полученные после переноса длинной строки.
local pendingRows = {}
local pendingIndex = 1

local pageSize = height - 1

-- =========================================================
-- ПЕРЕНОС СТРОК С УЧЁТОМ UNICODE
-- =========================================================

local function splitLine(line)
  local result = {}
  local index = 1
  local length = #line

  if length == 0 then
    result[1] = ""
    return result
  end

  while index <= length do
    local part = line:sub(index, index + width * 3)

    if #part <= width or unicode.wlen(part) <= width then
      result[#result + 1] = part
      break
    end

    local truncated = unicode.wtrunc(part, width)

    if not truncated or #truncated == 0 then
      break
    end

    result[#result + 1] = truncated
    index = index + #truncated
  end

  if #result == 0 then
    result[1] = line
  end

  return result
end

-- =========================================================
-- ЧТЕНИЕ СЛЕДУЮЩЕЙ СТРОКИ
-- =========================================================

local function readNextRow()
  if pendingIndex <= #pendingRows then
    local row = pendingRows[pendingIndex]
    pendingIndex = pendingIndex + 1
    return row
  end

  if eof then
    return nil
  end

  local success, line = pcall(reader.read, reader, "*l")

  if not success then
    error(line, 0)
  end

  if line == nil then
    eof = true
    closeInput()
    return nil
  end

  pendingRows = splitLine(line)
  pendingIndex = 1

  local row = pendingRows[pendingIndex]
  pendingIndex = pendingIndex + 1

  return row
end

-- =========================================================
-- ПОЛУЧЕНИЕ СТРОКИ ПО НОМЕРУ
-- =========================================================

local function getRow(index)
  if useScrollback and index <= #scrollback then
    return scrollback[index]
  end

  if not useScrollback then
    if index < position then
      return nil
    end

    return readNextRow()
  end

  while #scrollback < index do
    local row = readNextRow()

    if row == nil then
      return nil
    end

    scrollback[#scrollback + 1] = row
  end

  return scrollback[index]
end

-- =========================================================
-- ОТОБРАЖЕНИЕ СТРАНИЦЫ
-- =========================================================

local function renderPage()
  for row = 1, pageSize do
    local content = getRow(position + row - 1)

    term.setCursor(1, row)
    term.clearLine()

    if content then
      io.write(content)
    end
  end

  term.setCursor(1, height)
  term.clearLine()

  if eof then
    io.write("(КОНЕЦ) ")
  end

  if useScrollback then
    io.write("Q — выход | PgUp/PgDn — прокрутка")
  else
    io.write("Q — выход | История отключена")
  end
end

-- =========================================================
-- ПРОКРУТКА ВПЕРЁД
-- =========================================================

local function goForward(count)
  local moved = 0

  for _ = 1, count do
    local nextPosition = position + pageSize

    if getRow(nextPosition) == nil then
      break
    end

    position = position + 1
    moved = moved + 1
  end

  if moved > 0 then
    renderPage()
  end

  return moved
end

-- =========================================================
-- ПРОКРУТКА НАЗАД
-- =========================================================

local function goBack(count)
  if not useScrollback then
    return
  end

  local newPosition = math.max(1, position - count)

  if newPosition ~= position then
    position = newPosition
    renderPage()
  end
end

-- =========================================================
-- ПЕРЕХОД В КОНЕЦ ФАЙЛА
-- =========================================================

local function goEnd()
  if useScrollback then
    while not eof do
      local row = readNextRow()

      if row == nil then
        break
      end

      scrollback[#scrollback + 1] = row
    end

    position = math.max(
      1,
      #scrollback - pageSize + 1
    )
  else
    while true do
      local row = readNextRow()

      if row == nil then
        break
      end
    end

    position = position
  end

  renderPage()
end

-- =========================================================
-- ПЕРЕХОД В НАЧАЛО ФАЙЛА
-- =========================================================

local function goHome()
  if not useScrollback then
    return
  end

  if position ~= 1 then
    position = 1
    renderPage()
  end
end

-- =========================================================
-- ОСНОВНОЙ ЦИКЛ ПРОСМОТРА
-- =========================================================

local function run()
  renderPage()

  while true do
    term.setCursor(1, height)

    local event, _, _, code = term.pull()

    if event == "interrupted" then
      break
    end

    if event == "key_down" then
      if code == keys.q then
        break

      elseif code == keys["end"] then
        goEnd()

      elseif code == keys.home then
        goHome()

      elseif code == keys.space
        or code == keys.pageDown then

        goForward(pageSize)

      elseif code == keys.enter
        or code == keys.down then

        goForward(1)

      elseif code == keys.up then
        goBack(1)

      elseif code == keys.pageUp then
        goBack(pageSize)
      end
    end
  end
end

-- =========================================================
-- ЗАПУСК И ЗАВЕРШЕНИЕ
-- =========================================================

local success, reason = pcall(run)

closeInput()

term.setCursor(1, height)
term.clearLine()

if not success then
  writeError(reason)
  return 1
end

return 0
