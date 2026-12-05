
-- =========================================================
-- pcshopOS: EDIT — КОНСОЛЬНЫЙ РЕДАКТОР КОДА
-- =========================================================
-- Версия: 2.0.0
--
-- Возможности:
--   * Нумерация строк.
--   * Подсветка Lua, JSON и JavaScript.
--   * Автоматическое определение языка.
--   * Поиск текста с поддержкой вставки из буфера обмена.
--   * Прокрутка мышью.
--   * Сохранение файлов.
--   * Отмена последнего действия.
--   * Удаление строк и всего содержимого.
--   * Защита от потери несохранённых изменений.
--
-- Управление:
--   Ctrl + S       Сохранить.
--   Ctrl + W       Выйти.
--   Ctrl + F       Найти.
--   Ctrl + G       Следующее совпадение.
--   Ctrl + K       Удалить строку.
--   Ctrl + U       Отменить действие.
--   Ctrl + L       Очистить файл.
--   Стрелки        Перемещение курсора.
--   Home / End     Начало / конец строки.
--   PageUp/Down    Прокрутка.
--
-- =========================================================

local fs = require("filesystem")
local keyboard = require("keyboard")
local shell = require("shell")
local term = require("term")
local text = require("text")
local unicode = require("unicode")
local computer = require("computer")

local VERSION = "2.0.0"

-- =========================================================
-- ПРОВЕРКА ТЕРМИНАЛА
-- =========================================================

if not term.isAvailable() then
  io.stderr:write("edit: терминал недоступен.\n")
  return 1
end

local gpu = term.gpu()

if not gpu then
  io.stderr:write("edit: графический адаптер недоступен.\n")
  return 1
end

local args, options, reason = shell.parse(...)

if not args then
  io.stderr:write("edit: ", tostring(reason), "\n")
  return 1
end

if options.help then
  io.write([[
Использование:
  edit [ФАЙЛ]

Назначение:
  Консольный редактор файлов pcshopOS.

Горячие клавиши:
  Ctrl+S       Сохранить файл.
  Ctrl+W       Выйти.
  Ctrl+F       Поиск.
  Ctrl+G       Следующее совпадение.
  Ctrl+K       Удалить строку.
  Ctrl+U       Отменить действие.
  Ctrl+L       Очистить файл.

Поддерживаемые языки:
  Lua, JSON, JavaScript, обычный текст.
]])
  return 0
end

if options.version then
  io.write("pcshopOS EDIT, версия ", VERSION, "\n")
  return 0
end

if #args == 0 then
  io.stderr:write("Использование: edit <имя_файла>\n")
  return 1
end

local filename = shell.resolve(args[1])
local parentPath = fs.path(filename)

if fs.exists(parentPath) and not fs.isDirectory(parentPath) then
  io.stderr:write("edit: родительский путь не является каталогом.\n")
  return 1
end

if fs.isDirectory(filename) then
  io.stderr:write("edit: указанный путь является каталогом.\n")
  return 1
end

local fileSystem = fs.get(filename)

local readonly = options.r or
  (fileSystem ~= nil and fileSystem.isReadOnly())

if not fileSystem and not fs.exists(filename) then
  local parentFS = fs.get(parentPath)

  if parentFS and parentFS.isReadOnly() then
    readonly = true
  end
end

if not fs.exists(filename) and readonly then
  io.stderr:write("edit: файловая система доступна только для чтения.\n")
  return 1
end

-- =========================================================
-- ЦВЕТОВАЯ ПАЛИТРА
-- =========================================================

local COLORS = {
  background = 0x10141D,
  foreground = 0xD6DEEB,

  header = 0x182333,
  headerText = 0x67D9EF,

  gutter = 0x151D29,
  lineNumber = 0x62758B,
  currentLine = 0x233349,

  status = 0x1B2939,
  statusText = 0xA9D6E5,

  keyword = 0xC792EA,
  string = 0xC3E88D,
  number = 0xF78C6C,
  comment = 0x637777,
  functionName = 0x82AAFF,
  operator = 0x89DDFF,
  boolean = 0xFFCB6B,
  punctuation = 0xB0BEC5,
  property = 0xF07178,

  selection = 0x334A65,
  search = 0xE5C07B,
  error = 0xFF6B6B,
  success = 0xA6E3A1
}

-- =========================================================
-- СОСТОЯНИЕ РЕДАКТОРА
-- =========================================================

local buffer = {}
local running = true
local dirty = false

local cursorX = 1
local cursorY = 1

local scrollX = 0
local scrollY = 0

local undoStack = {}
local MAX_UNDO = 50

local findText = ""
local lastSearch = ""

local clipboardBuffer = ""

local language = "text"

local areaX, areaY, areaW, areaH
local gutterWidth = 5
local contentHeight

-- =========================================================
-- ОПРЕДЕЛЕНИЕ ЯЗЫКА
-- =========================================================

local extension = filename:match("%.([^%.]+)$")

if extension then
  extension = extension:lower()
end

if extension == "lua" then
  language = "lua"
elseif extension == "json" then
  language = "json"
elseif extension == "js" or extension == "mjs" or extension == "cjs" then
  language = "javascript"
end

-- =========================================================
-- ЦВЕТОВОЙ ВЫВОД
-- =========================================================

local function setColor(color)
  gpu.setForeground(color)
end

local function setBackground(color)
  gpu.setBackground(color)
end

local function writeAt(x, y, value, color, background)
  if color then
    setColor(color)
  end

  if background then
    setBackground(background)
  end

  gpu.set(x, y, value)
end

-- =========================================================
-- СОХРАНЕНИЕ ИСТОРИИ ИЗМЕНЕНИЙ
-- =========================================================

local function saveUndo()
  local snapshot = {}

  for i = 1, #buffer do
    snapshot[i] = buffer[i]
  end

  undoStack[#undoStack + 1] = {
    buffer = snapshot,
    x = cursorX,
    y = cursorY
  }

  if #undoStack > MAX_UNDO then
    table.remove(undoStack, 1)
  end
end

local function undo()
  local previous = table.remove(undoStack)

  if not previous then
    return false
  end

  buffer = previous.buffer
  cursorX = previous.x
  cursorY = previous.y

  dirty = true

  return true
end

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function line()
  return buffer[cursorY] or ""
end

local function lineLength()
  return unicode.wlen(line())
end

local function clampCursor()
  cursorY = math.max(1, math.min(#buffer, cursorY))
  cursorX = math.max(1, math.min(lineLength() + 1, cursorX))
end

local function updateViewport()
  clampCursor()

  local visibleHeight = contentHeight
  local visibleWidth = areaW - gutterWidth

  if cursorY <= scrollY then
    scrollY = cursorY - 1
  elseif cursorY > scrollY + visibleHeight then
    scrollY = cursorY - visibleHeight
  end

  if cursorX <= scrollX then
    scrollX = cursorX - 1
  elseif cursorX > scrollX + visibleWidth then
    scrollX = cursorX - visibleWidth
  end

  scrollY = math.max(0, scrollY)
  scrollX = math.max(0, scrollX)
end

local function cursorPosition()
  return gutterWidth + cursorX - scrollX,
         cursorY - scrollY
end

-- =========================================================
-- ПОДСВЕТКА СИНТАКСИСА
-- =========================================================

local luaKeywords = {
  ["and"] = true,
  ["break"] = true,
  ["do"] = true,
  ["else"] = true,
  ["elseif"] = true,
  ["end"] = true,
  ["false"] = true,
  ["for"] = true,
  ["function"] = true,
  ["goto"] = true,
  ["if"] = true,
  ["in"] = true,
  ["local"] = true,
  ["nil"] = true,
  ["not"] = true,
  ["or"] = true,
  ["repeat"] = true,
  ["return"] = true,
  ["then"] = true,
  ["true"] = true,
  ["until"] = true,
  ["while"] = true
}

local jsKeywords = {
  ["async"] = true,
  ["await"] = true,
  ["break"] = true,
  ["case"] = true,
  ["catch"] = true,
  ["class"] = true,
  ["const"] = true,
  ["continue"] = true,
  ["debugger"] = true,
  ["default"] = true,
  ["delete"] = true,
  ["do"] = true,
  ["else"] = true,
  ["export"] = true,
  ["extends"] = true,
  ["false"] = true,
  ["finally"] = true,
  ["for"] = true,
  ["from"] = true,
  ["function"] = true,
  ["if"] = true,
  ["import"] = true,
  ["in"] = true,
  ["instanceof"] = true,
  ["let"] = true,
  ["new"] = true,
  ["null"] = true,
  ["of"] = true,
  ["return"] = true,
  ["static"] = true,
  ["super"] = true,
  ["switch"] = true,
  ["this"] = true,
  ["throw"] = true,
  ["true"] = true,
  ["try"] = true,
  ["typeof"] = true,
  ["undefined"] = true,
  ["var"] = true,
  ["void"] = true,
  ["while"] = true,
  ["yield"] = true
}

local function isDigit(char)
  return char and char:match("%d") ~= nil
end

local function isIdentifierStart(char)
  return char and char:match("[%a_$]") ~= nil
end

local function isIdentifier(char)
  return char and char:match("[%w_$]") ~= nil
end

local function tokenize(source)
  local tokens = {}
  local position = 1
  local length = #source

  local function add(value, color)
    tokens[#tokens + 1] = {
      value = value,
      color = color
    }
  end

  while position <= length do
    local char = source:sub(position, position)
    local nextChar = source:sub(position + 1, position + 1)

    -- Пробелы.
    if char:match("%s") then
      local start = position

      while position <= length and
        source:sub(position, position):match("%s") do
        position = position + 1
      end

      add(source:sub(start, position - 1), COLORS.foreground)

    -- Комментарии Lua.
    elseif language == "lua" and char == "-" and nextChar == "-" then
      add(source:sub(position), COLORS.comment)
      break

    -- Комментарии JavaScript.
    elseif language == "javascript" and char == "/" and nextChar == "/" then
      add(source:sub(position), COLORS.comment)
      break

    -- Многострочные комментарии JavaScript.
    elseif language == "javascript" and char == "/" and nextChar == "*" then
      local finish = source:find("*/", position + 2, true)

      if finish then
        add(source:sub(position, finish + 1), COLORS.comment)
        position = finish + 2
      else
        add(source:sub(position), COLORS.comment)
        break
      end

    -- Строки.
    elseif char == '"' or char == "'" or
      (language == "javascript" and char == "`") then

      local quote = char
      local start = position
      position = position + 1

      while position <= length do
        local current = source:sub(position, position)

        if current == "\\" then
          position = position + 2
        elseif current == quote then
          position = position + 1
          break
        else
          position = position + 1
        end
      end

      add(source:sub(start, position - 1), COLORS.string)

    -- Числа.
    elseif isDigit(char) then
      local start = position
      position = position + 1

      while position <= length do
        local current = source:sub(position, position)

        if current:match("[%w%.]") then
          position = position + 1
        else
          break
        end
      end

      add(source:sub(start, position - 1), COLORS.number)

    -- Идентификаторы и ключевые слова.
    elseif isIdentifierStart(char) then
      local start = position
      position = position + 1

      while position <= length and
        isIdentifier(source:sub(position, position)) do
        position = position + 1
      end

      local word = source:sub(start, position - 1)
      local color = COLORS.foreground

      if language == "lua" and luaKeywords[word] then
        color = COLORS.keyword
      elseif language == "javascript" and jsKeywords[word] then
        color = COLORS.keyword
      elseif language == "json" then
        if word == "true" or word == "false" or word == "null" then
          color = COLORS.boolean
        end
      end

      if color == COLORS.foreground and
        source:sub(position):match("^%s*%(") then
        color = COLORS.functionName
      end

      add(word, color)

    -- Операторы и знаки.
    else
      local color = COLORS.punctuation

      if char:match("[=+*/<>!%-%%%^~]") then
        color = COLORS.operator
      elseif char == ":" and language == "json" then
        color = COLORS.operator
      end

      add(char, color)
      position = position + 1
    end
  end

  return tokens
end

local function drawHighlightedLine(x, y, width, source)
  local tokens = tokenize(source)
  local visibleStart = scrollX + 1
  local visibleEnd = scrollX + width

  local currentPosition = 1

  for i = 1, #tokens do
    local token = tokens[i]
    local value = token.value
    local tokenWidth = unicode.wlen(value)

    local tokenStart = currentPosition
    local tokenEnd = currentPosition + tokenWidth - 1

    if tokenEnd >= visibleStart and tokenStart <= visibleEnd then
      local skip = math.max(0, visibleStart - tokenStart)
      local shown = unicode.sub(value, skip + 1)

      local remaining = visibleEnd - math.max(tokenStart, visibleStart) + 1

      if unicode.wlen(shown) > remaining then
        shown = unicode.wtrunc(shown, remaining + 1)
      end

      local drawX = x + math.max(tokenStart, visibleStart) - visibleStart

      if shown ~= "" then
        writeAt(drawX, y, shown, token.color, COLORS.background)
      end
    end

    currentPosition = tokenEnd + 1
  end
end

-- =========================================================
-- ОТРИСОВКА СТРОКИ
-- =========================================================

local function drawLine(index)
  local visibleRow = index - scrollY

  if visibleRow < 1 or visibleRow > contentHeight then
    return
  end

  local y = areaY + visibleRow - 1
  local current = index == cursorY

  setBackground(current and COLORS.currentLine or COLORS.background)
  gpu.fill(areaX, y, areaW, 1, " ")

  -- Номер строки.
  setBackground(COLORS.gutter)
  setColor(current and COLORS.headerText or COLORS.lineNumber)

  local number = tostring(index)
  number = text.padLeft(number, gutterWidth - 1)

  gpu.set(areaX, y, number .. " ")

  -- Содержимое строки.
  setBackground(current and COLORS.currentLine or COLORS.background)

  drawHighlightedLine(
    areaX + gutterWidth,
    y,
    areaW - gutterWidth,
    buffer[index] or ""
  )
end

-- =========================================================
-- ВЕРХНЯЯ ПАНЕЛЬ
-- =========================================================

local function drawHeader()
  setBackground(COLORS.header)
  setColor(COLORS.headerText)

  gpu.fill(areaX, areaY - 1, areaW, 1, " ")

  local title = " pcshopOS EDIT "
  local fileName = fs.name(filename)

  local info = " " .. fileName .. " "
  local lang = " " .. language:upper() .. " "

  if dirty then
    info = info .. "*"
  end

  gpu.set(areaX, areaY - 1, title)

  local infoX = areaX + areaW - unicode.wlen(info) - unicode.wlen(lang)

  if infoX > areaX + unicode.wlen(title) then
    gpu.set(infoX, areaY - 1, info)
    gpu.set(infoX + unicode.wlen(info), areaY - 1, lang)
  end
end

-- =========================================================
-- СТАТУСНАЯ ПАНЕЛЬ
-- =========================================================

local statusMessage = ""

local function setStatus(message)
  statusMessage = tostring(message or "")
end

local function drawStatus()
  local y = areaY + contentHeight

  setBackground(COLORS.status)
  setColor(COLORS.statusText)

  gpu.fill(areaX, y, areaW, 1, " ")

  local state = readonly and " ТОЛЬКО ЧТЕНИЕ " or
    (dirty and " ИЗМЕНЕНО " or " СОХРАНЕНО ")

  local position = string.format(
    " %d:%d ",
    cursorY,
    cursorX
  )

  local status = statusMessage

  if status == "" then
    status = state .. " | " .. language:upper()
  end

  local available = areaW -
    unicode.wlen(position) -
    unicode.wlen(state)

  if unicode.wlen(status) > available then
    status = unicode.wtrunc(status, math.max(1, available))
  end

  gpu.set(areaX, y, status)

  gpu.set(
    areaX + areaW - unicode.wlen(position),
    y,
    position
  )
end

-- =========================================================
-- НИЖНЯЯ ПАНЕЛЬ
-- =========================================================

local function drawFooter()
  local y = areaY + contentHeight + 1

  setBackground(COLORS.header)
  setColor(COLORS.headerText)

  gpu.fill(areaX, y, areaW, 1, " ")

  local footer = " ^S Сохранить  ^W Выход  ^F Поиск  ^K Удалить  ^U Отмена  ^L Очистить "

  if unicode.wlen(footer) > areaW then
    footer = unicode.wtrunc(footer, areaW + 1)
  end

  gpu.set(areaX, y, footer)
end

-- =========================================================
-- ПОЛНАЯ ОТРИСОВКА
-- =========================================================

local function redraw()
  updateViewport()

  drawHeader()

  for row = 1, contentHeight do
    local index = row + scrollY

    if index <= #buffer then
      drawLine(index)
    else
      local y = areaY + row - 1

      setBackground(COLORS.background)
      gpu.fill(areaX, y, areaW, 1, " ")
    end
  end

  drawStatus()
  drawFooter()

  local x, y = cursorPosition()

  term.setCursor(
    x + gutterWidth - 1,
    y
  )

  term.setCursorBlink(true)
end

-- =========================================================
-- СОХРАНЕНИЕ ФАЙЛА
-- =========================================================

local function saveFile()
  if readonly then
    setStatus("Ошибка: файл доступен только для чтения.")
    return false
  end

  if not fs.exists(parentPath) then
    local ok, reason = fs.makeDirectory(parentPath)

    if not ok then
      setStatus("Ошибка создания каталога: " .. tostring(reason))
      return false
    end
  end

  local file, reason = io.open(filename, "w")

  if not file then
    setStatus("Ошибка сохранения: " .. tostring(reason))
    return false
  end

  local success, writeReason = pcall(function()
    for i = 1, #buffer do
      file:write(buffer[i])

      if i < #buffer then
        file:write("\n")
      end
    end
  end)

  local closeOk, closeReason = pcall(file.close, file)

  if not success then
    setStatus("Ошибка записи: " .. tostring(writeReason))
    return false
  end

  if not closeOk then
    setStatus("Ошибка закрытия файла: " .. tostring(closeReason))
    return false
  end

  dirty = false
  undoStack = {}

  setStatus("Файл успешно сохранён.")

  return true
end

-- =========================================================
-- ПЕРЕМЕЩЕНИЕ КУРСОРА
-- =========================================================

local function moveLeft()
  if cursorX > 1 then
    cursorX = cursorX - 1
  elseif cursorY > 1 then
    cursorY = cursorY - 1
    cursorX = lineLength() + 1
  end
end

local function moveRight()
  if cursorX <= lineLength() then
    cursorX = cursorX + 1
  elseif cursorY < #buffer then
    cursorY = cursorY + 1
    cursorX = 1
  end
end

local function moveUp()
  cursorY = math.max(1, cursorY - 1)
  clampCursor()
end

local function moveDown()
  cursorY = math.min(#buffer, cursorY + 1)
  clampCursor()
end

local function moveHome()
  cursorX = 1
end

local function moveEnd()
  cursorX = lineLength() + 1
end

-- =========================================================
-- ВСТАВКА ТЕКСТА
-- =========================================================

local function insertText(value)
  if readonly or not value or value == "" then
    return
  end

  saveUndo()

  local current = line()
  local index = unicode.len(
    unicode.wtrunc(current, cursorX - 1)
  ) + 1

  local before = unicode.sub(current, 1, index - 1)
  local after = unicode.sub(current, index)

  buffer[cursorY] = before .. value .. after

  cursorX = cursorX + unicode.wlen(value)
  dirty = true
end

-- =========================================================
-- НОВАЯ СТРОКА
-- =========================================================

local function insertNewLine()
  if readonly then
    return
  end

  saveUndo()

  local current = line()
  local index = unicode.len(
    unicode.wtrunc(current, cursorX - 1)
  ) + 1

  local before = unicode.sub(current, 1, index - 1)
  local after = unicode.sub(current, index)

  buffer[cursorY] = before

  table.insert(buffer, cursorY + 1, after)

  cursorY = cursorY + 1
  cursorX = 1

  dirty = true
end

-- =========================================================
-- BACKSPACE
-- =========================================================

local function backspace()
  if readonly then
    return
  end

  if cursorX > 1 then
    saveUndo()

    local current = line()
    local index = unicode.len(
      unicode.wtrunc(current, cursorX - 2)
    ) + 1

    buffer[cursorY] =
      unicode.sub(current, 1, index - 1) ..
      unicode.sub(current, index + 1)

    cursorX = cursorX - 1
    dirty = true

  elseif cursorY > 1 then
    saveUndo()

    local previousLength = unicode.wlen(buffer[cursorY - 1])

    buffer[cursorY - 1] =
      buffer[cursorY - 1] .. buffer[cursorY]

    table.remove(buffer, cursorY)

    cursorY = cursorY - 1
    cursorX = previousLength + 1

    dirty = true
  end
end

-- =========================================================
-- УДАЛЕНИЕ СИМВОЛА
-- =========================================================

local function deleteCharacter()
  if readonly then
    return
  end

  if cursorX <= lineLength() then
    saveUndo()

    local current = line()
    local index = unicode.len(
      unicode.wtrunc(current, cursorX - 1)
    ) + 1

    buffer[cursorY] =
      unicode.sub(current, 1, index - 1) ..
      unicode.sub(current, index + 1)

    dirty = true

  elseif cursorY < #buffer then
    saveUndo()

    buffer[cursorY] =
      buffer[cursorY] .. buffer[cursorY + 1]

    table.remove(buffer, cursorY + 1)

    dirty = true
  end
end

-- =========================================================
-- УДАЛЕНИЕ СТРОКИ — CTRL + K
-- =========================================================

local function deleteLine()
  if readonly then
    return
  end

  saveUndo()

  table.remove(buffer, cursorY)

  if #buffer == 0 then
    buffer[1] = ""
  end

  clampCursor()
  dirty = true

  setStatus("Строка удалена.")
end

-- =========================================================
-- ОЧИСТКА ФАЙЛА — CTRL + L
-- =========================================================

local function clearFile()
  if readonly then
    return
  end

  saveUndo()

  buffer = {""}
  cursorX = 1
  cursorY = 1

  dirty = true

  setStatus("Содержимое файла очищено.")
end

-- =========================================================
-- ВСТАВКА ИЗ БУФЕРА ОБМЕНА
-- =========================================================

local function pasteClipboard(value)
  if readonly then
    return
  end

  value = value:gsub("\r\n", "\n")
  value = value:gsub("\r", "\n")

  local parts = {}

  for part in (value .. "\n"):gmatch("(.-)\n") do
    parts[#parts + 1] = part
  end

  if #parts == 0 then
    return
  end

  if #parts == 1 then
    insertText(parts[1])
    return
  end

  saveUndo()

  local current = line()

  local index = unicode.len(
    unicode.wtrunc(current, cursorX - 1)
  ) + 1

  local before = unicode.sub(current, 1, index - 1)
  local after = unicode.sub(current, index)

  buffer[cursorY] = before .. parts[1]

  for i = 2, #parts - 1 do
    table.insert(buffer, cursorY + i - 1, parts[i])
  end

  table.insert(
    buffer,
    cursorY + #parts - 1,
    parts[#parts] .. after
  )

  cursorY = cursorY + #parts - 1
  cursorX = unicode.wlen(parts[#parts]) + 1

  dirty = true
end

-- =========================================================
-- ПОИСК
-- =========================================================

local function findNext()
  if findText == "" then
    return false
  end

  local startY = cursorY
  local startX = cursorX

  for offset = 0, #buffer - 1 do
    local row = ((startY + offset - 1) % #buffer) + 1
    local searchStart = offset == 0 and startX or 1

    local byteStart = unicode.len(
      unicode.wtrunc(buffer[row], searchStart - 1)
    ) + 1

    local position = buffer[row]:find(
      findText,
      byteStart,
      true
    )

    if position then
      cursorY = row
      cursorX = unicode.wlen(
        buffer[row]:sub(1, position - 1)
      ) + 1

      lastSearch = findText

      setStatus("Найдено: " .. findText)

      return true
    end
  end

  setStatus("Совпадений не найдено.")
  return false
end

local function searchPrompt()
  local query = findText

  while true do
    redraw()

    local y = areaY + contentHeight

    setBackground(COLORS.status)
    setColor(COLORS.headerText)

    gpu.fill(areaX, y, areaW, 1, " ")

    local prompt = " Поиск: " .. query

    gpu.set(areaX, y, unicode.wtrunc(prompt, areaW + 1))

    term.setCursor(
      math.min(areaW, unicode.wlen(prompt) + 1),
      contentHeight + 1
    )

    local event, address, a, b = term.pull()

    if event == "clipboard" and address == term.keyboard() then
      query = query .. tostring(a)

    elseif event == "key_down" and address == term.keyboard() then
      local char = a
      local code = b

      if code == keyboard.keys.enter then
        findText = query
        if findNext() then
          lastSearch = findText
        end
        return

      elseif code == keyboard.keys.esc then
        return

      elseif code == keyboard.keys.back then
        query = unicode.sub(query, 1, -2)

      elseif code == keyboard.keys.v and keyboard.isControlDown() then
        -- Вставка осуществляется событием clipboard.
      elseif not keyboard.isControl(char) then
        query = query .. unicode.char(char)
      end
    end
  end
end

-- =========================================================
-- ВЫХОД И ПРОВЕРКА ИЗМЕНЕНИЙ
-- =========================================================

local function closeEditor()
  if dirty and not readonly then
    setStatus("Есть несохранённые изменения! Сохранить? Y/N")

    while true do
      redraw()

      local event, address, char, code = term.pull("key_down")

      if address == term.keyboard() then
        if char == string.byte("y") or char == string.byte("Y") then
          if saveFile() then
            running = false
          end
          return

        elseif char == string.byte("n") or char == string.byte("N") then
          running = false
          return

        elseif code == keyboard.keys.esc then
          setStatus("Выход отменён.")
          return
        end
      end
    end
  else
    running = false
  end
end

-- =========================================================
-- ОБРАБОТКА КЛАВИШ
-- =========================================================

local function onKeyDown(char, code)
  local control = keyboard.isControlDown()

  if control then
    local key = unicode.char(char):lower()

    if key == "s" then
      saveFile()

    elseif key == "w" then
      closeEditor()

    elseif key == "f" then
      searchPrompt()

    elseif key == "g" then
      if lastSearch ~= "" then
        findText = lastSearch
        moveRight()
        findNext()
      end

    elseif key == "k" then
      deleteLine()

    elseif key == "u" then
      if undo() then
        setStatus("Последнее действие отменено.")
      else
        setStatus("Нет действий для отмены.")
      end

    elseif key == "l" then
      clearFile()
    end

    return
  end

  if code == keyboard.keys.left then
    moveLeft()

  elseif code == keyboard.keys.right then
    moveRight()

  elseif code == keyboard.keys.up then
    moveUp()

  elseif code == keyboard.keys.down then
    moveDown()

  elseif code == keyboard.keys.home then
    moveHome()

  elseif code == keyboard.keys.ende then
    moveEnd()

  elseif code == keyboard.keys.pageUp then
    cursorY = math.max(1, cursorY - contentHeight)
    clampCursor()

  elseif code == keyboard.keys.pageDown then
    cursorY = math.min(#buffer, cursorY + contentHeight)
    clampCursor()

  elseif code == keyboard.keys.back then
    backspace()

  elseif code == keyboard.keys.delete then
    deleteCharacter()

  elseif code == keyboard.keys.enter then
    insertNewLine()

  elseif code == keyboard.keys.tab then
    insertText("  ")

  elseif not keyboard.isControl(char) and
    char ~= 0 and char ~= nil then

    insertText(unicode.char(char))
  end
end

-- =========================================================
-- РАЗМЕРЫ ТЕРМИНАЛА
-- =========================================================

local function updateArea()
  areaX, areaY, areaW, areaH = term.getGlobalArea()

  if areaW < 20 or areaH < 5 then
    return false
  end

  gutterWidth = math.max(4, #tostring(#buffer) + 2)

  contentHeight = areaH - 3

  return true
end

-- =========================================================
-- ЗАГРУЗКА ФАЙЛА
-- =========================================================

local function loadFile()
  local file, reason = io.open(filename, "r")

  if not file then
    if fs.exists(filename) then
      return false, reason
    end

    buffer = {""}
    dirty = false

    return true
  end

  buffer = {}

  local success, loadReason = pcall(function()
    for value in file:lines() do
      buffer[#buffer + 1] = value
    end
  end)

  file:close()

  if not success then
    return false, loadReason
  end

  if #buffer == 0 then
    buffer = {""}
  end

  dirty = false

  return true
end

local loaded, loadReason = loadFile()

if not loaded then
  io.stderr:write(
    "edit: ошибка чтения файла: ",
    tostring(loadReason),
    "\n"
  )
  return 1
end

-- =========================================================
-- ЗАПУСК РЕДАКТОРА
-- =========================================================

local oldForeground = gpu.getForeground()
local oldBackground = gpu.getBackground()

term.setCursorBlink(false)

local function finish()
  pcall(term.clear)
  pcall(term.setCursor, 1, 1)
  pcall(term.setCursorBlink, true)

  if oldForeground then
    pcall(gpu.setForeground, oldForeground)
  end

  if oldBackground then
    pcall(gpu.setBackground, oldBackground)
  end
end

local success, editorError = pcall(function()
  if not updateArea() then
    error("размер терминала слишком мал.")
  end

  setBackground(COLORS.background)
  setColor(COLORS.foreground)

  term.clear()

  while running do
    redraw()

    local event, address, a, b, c = term.pull()

    if event == "key_down" and address == term.keyboard() then
      onKeyDown(a, b)

    elseif event == "clipboard" and address == term.keyboard() then
      pasteClipboard(a)

    elseif event == "scroll" and address == term.screen() then
      cursorY = math.max(
        1,
        math.min(#buffer, cursorY - c * 3)
      )

    elseif event == "touch" and address == term.screen() then
      local x = a - areaX + 1
      local y = b - areaY + 1

      if y >= 1 and y <= contentHeight then
        cursorY = y + scrollY

        if x > gutterWidth then
          cursorX = x - gutterWidth + scrollX
        else
          cursorX = 1
        end

        clampCursor()
      end

    elseif event == "drag" and address == term.screen() then
      local x = a - areaX + 1
      local y = b - areaY + 1

      if y >= 1 and y <= contentHeight then
        cursorY = y + scrollY

        if x > gutterWidth then
          cursorX = x - gutterWidth + scrollX
        else
          cursorX = 1
        end

        clampCursor()
      end

    elseif event == "screen_resized" then
      updateArea()
    end
  end
end)

finish()

if not success then
  io.stderr:write(
    "edit: внутренняя ошибка редактора: ",
    tostring(editorError),
    "\n"
  )

  return 1
end

return 0
