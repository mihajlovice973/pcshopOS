
-- =========================================================
-- pcshopOS: EDIT — КОНСОЛЬНЫЙ РЕДАКТОР КОДА
-- =========================================================
-- Версия: 3.1.1
--
-- Возможности:
--   * Нумерация строк.
--   * Подсветка Lua, JSON и JavaScript.
--   * Автоматическое определение языка.
--   * Поддержка Unicode и кириллицы.
--   * Поиск текста.
--   * Вставка из буфера обмена.
--   * Вставка по средней кнопке мыши (если клиент
--     отправляет событие clipboard).
--   * Прокрутка мышью без перемещения курсора.
--   * Сохранение файлов.
--   * Отмена последнего действия.
--   * Удаление строк и содержимого.
--   * Защита несохранённых изменений.
--   * Проверка ошибок файловых операций.
--
-- Управление:
--   Ctrl + S       Сохранить.
--   Ctrl + W       Выйти.
--   Ctrl + F       Поиск.
--   Ctrl + G       Следующее совпадение.
--   Ctrl + K       Удалить строку.
--   Ctrl + U       Отменить действие.
--   Ctrl + O       Очистить файл.
--   Ctrl + V       Вставить из буфера обмена.
--   Средняя кнопка Вставить (если доступно событие clipboard).
--   Стрелки        Перемещение курсора.
--   Home / End     Начало / конец строки.
--   PageUp/Down    Перемещение на страницу.
--
-- =========================================================

local fs = require("filesystem")
local keyboard = require("keyboard")
local shell = require("shell")
local term = require("term")
local text = require("text")
local unicode = require("unicode")
local event = require("event")

local VERSION = "3.1.1"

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
  edit [ОПЦИИ] <ФАЙЛ>

Опции:
  -h, --help       Показать справку.
  -v, --version    Показать версию.
  -r               Открыть только для чтения.

Горячие клавиши:
  Ctrl+S       Сохранить файл.
  Ctrl+W       Выйти.
  Ctrl+F       Поиск.
  Ctrl+G       Следующее совпадение.
  Ctrl+K       Удалить строку.
  Ctrl+U       Отменить действие.
  Ctrl+O       Очистить файл.
  Ctrl+V       Вставить из буфера обмена.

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
local readonly = options.r == true

if fileSystem then
  readonly = readonly or fileSystem.isReadOnly()
end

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

  selection = 0x334A65,
  search = 0xE5C07B,
  error = 0xFF6B6B,
  success = 0xA6E3A1
}

-- =========================================================
-- СОСТОЯНИЕ РЕДАКТОРА
-- =========================================================

local buffer = {""}

local running = true
local dirty = false
local screenDirty = true

local cursorX = 1
local cursorY = 1

local scrollX = 0
local scrollY = 0

local undoStack = {}
local MAX_UNDO = 30

local findText = ""
local lastSearch = ""

local language = "text"

local areaX, areaY, areaW, areaH
local gutterWidth = 5
local contentHeight = 1

local statusMessage = ""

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
elseif extension == "js" or
       extension == "mjs" or
       extension == "cjs" then
  language = "javascript"
end

-- =========================================================
-- ОТРИСОВКА И ЦВЕТА
-- =========================================================

local function invalidate()
  screenDirty = true
end

local function setColor(color)
  gpu.setForeground(color)
end

local function setBackground(color)
  gpu.setBackground(color)
end

local function writeAt(x, y, value, color, background)
  if not value or value == "" then
    return
  end

  if color then
    setColor(color)
  end

  if background then
    setBackground(background)
  end

  gpu.set(x, y, value)
end

local function setStatus(message)
  statusMessage = tostring(message or "")
  invalidate()
end

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ UNICODE
-- =========================================================

local function line()
  return buffer[cursorY] or ""
end

local function lineLength(value)
  return unicode.len(value or "")
end

local function displayWidth(value)
  return unicode.wlen(value or "")
end

local function prefix(value, count)
  return unicode.sub(value or "", 1, count)
end

local function suffix(value, start)
  return unicode.sub(value or "", start)
end

local function charAt(value, position)
  return unicode.sub(value or "", position, position)
end

local function charToByte(value, position)
  if position <= 1 then
    return 1
  end

  return #unicode.sub(value, 1, position - 1) + 1
end

local function clampCursor()
  if #buffer == 0 then
    buffer[1] = ""
  end

  cursorY = math.max(1, math.min(#buffer, cursorY))

  cursorX = math.max(
    1,
    math.min(lineLength(line()) + 1, cursorX)
  )
end

local function cursorDisplayX()
  return displayWidth(prefix(line(), cursorX - 1)) + 1
end

-- =========================================================
-- ПРОКРУТКА
-- =========================================================

local function updateViewport()
  clampCursor()

  local visibleHeight = math.max(1, contentHeight)
  local visibleWidth = math.max(1, areaW - gutterWidth)

  scrollY = math.max(
    0,
    math.min(
      scrollY,
      math.max(0, #buffer - visibleHeight)
    )
  )

  local displayX = cursorDisplayX()

  if displayX <= scrollX then
    scrollX = displayX - 1
  elseif displayX > scrollX + visibleWidth then
    scrollX = displayX - visibleWidth
  end

  scrollX = math.max(0, scrollX)
end

local function ensureCursorVisible()
  clampCursor()

  if cursorY <= scrollY then
    scrollY = cursorY - 1
  elseif cursorY > scrollY + contentHeight then
    scrollY = cursorY - contentHeight
  end

  scrollY = math.max(
    0,
    math.min(
      scrollY,
      math.max(0, #buffer - contentHeight)
    )
  )

  local displayX = cursorDisplayX()
  local visibleWidth = math.max(1, areaW - gutterWidth)

  if displayX <= scrollX then
    scrollX = displayX - 1
  elseif displayX > scrollX + visibleWidth then
    scrollX = displayX - visibleWidth
  end

  scrollX = math.max(0, scrollX)
end

local function cursorPosition()
  local x = areaX + gutterWidth +
    cursorDisplayX() - scrollX - 1

  local y = areaY + cursorY - scrollY - 1

  return x, y
end

-- =========================================================
-- ИСТОРИЯ ИЗМЕНЕНИЙ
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

  clampCursor()
  ensureCursorVisible()
  invalidate()

  return true
end

-- =========================================================
-- КЛЮЧЕВЫЕ СЛОВА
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

-- =========================================================
-- ПРОВЕРКА СИМВОЛОВ
-- =========================================================

local function isDigit(char)
  return char ~= "" and char:match("^%d$") ~= nil
end

local function isAsciiIdentifierStart(char)
  return char ~= "" and char:match("^[%a_$]$") ~= nil
end

local function isAsciiIdentifier(char)
  return char ~= "" and char:match("^[%w_$]$") ~= nil
end

local function isIdentifierStart(char)
  if char == "" then
    return false
  end

  if isAsciiIdentifierStart(char) then
    return true
  end

  return char:byte(1) >= 128
end

local function isIdentifier(char)
  if char == "" then
    return false
  end

  if isAsciiIdentifier(char) then
    return true
  end

  return char:byte(1) >= 128
end

-- =========================================================
-- ТОКЕНИЗАТОР
-- =========================================================

local function tokenize(source)
  local tokens = {}
  local position = 1
  local length = unicode.len(source)

  local function add(value, color)
    if value ~= "" then
      tokens[#tokens + 1] = {
        value = value,
        color = color
      }
    end
  end

  local function restFrom(pos)
    return unicode.sub(source, pos)
  end

  while position <= length do
    local char = charAt(source, position)
    local nextChar = charAt(source, position + 1)

    if char:match("^%s$") then
      local start = position

      repeat
        position = position + 1
      until position > length or
        not charAt(source, position):match("^%s$")

      add(
        unicode.sub(source, start, position - 1),
        COLORS.foreground
      )

    elseif language == "lua" and
      char == "-" and nextChar == "-" then

      add(restFrom(position), COLORS.comment)
      break

    elseif language == "javascript" and
      char == "/" and nextChar == "/" then

      add(restFrom(position), COLORS.comment)
      break

    elseif language == "javascript" and
      char == "/" and nextChar == "*" then

      local startByte = charToByte(source, position)
      local finishByte = source:find("*/", startByte + 2, true)

      if finishByte then
        local comment = source:sub(startByte, finishByte + 1)
        add(comment, COLORS.comment)

        local consumed = unicode.len(comment)
        position = position + consumed
      else
        add(restFrom(position), COLORS.comment)
        break
      end

    elseif char == '"' or char == "'" or
      (language == "javascript" and char == "`") then

      local quote = char
      local start = position

      position = position + 1

      while position <= length do
        local current = charAt(source, position)

        if current == "\\" then
          position = position + 2
        elseif current == quote then
          position = position + 1
          break
        else
          position = position + 1
        end
      end

      add(
        unicode.sub(source, start, math.min(position - 1, length)),
        COLORS.string
      )

    elseif isDigit(char) then
      local start = position

      position = position + 1

      while position <= length do
        local current = charAt(source, position)

        if current:match("^[%w%.]$") then
          position = position + 1
        else
          break
        end
      end

      add(
        unicode.sub(source, start, position - 1),
        COLORS.number
      )

    elseif isIdentifierStart(char) then
      local start = position

      position = position + 1

      while position <= length and
        isIdentifier(charAt(source, position)) do
        position = position + 1
      end

      local word = unicode.sub(source, start, position - 1)
      local color = COLORS.foreground

      if language == "lua" and luaKeywords[word] then
        color = COLORS.keyword

      elseif language == "javascript" and jsKeywords[word] then
        color = COLORS.keyword

      elseif language == "json" then
        if word == "true" or
           word == "false" or
           word == "null" then
          color = COLORS.boolean
        end
      end

      if color == COLORS.foreground then
        local rest = restFrom(position)

        if rest:match("^%s*%(") then
          color = COLORS.functionName
        end
      end

      add(word, color)

    else
      local color = COLORS.punctuation

      if char:match("^[=+*/<>!%-%%%^~]$") then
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

-- =========================================================
-- ОТРИСОВКА ПОДСВЕТКИ
-- =========================================================

local function drawHighlightedLine(x, y, width, source)
  local tokens = tokenize(source)

  local visibleStart = scrollX + 1
  local visibleEnd = scrollX + width

  local currentPosition = 1

  for i = 1, #tokens do
    local token = tokens[i]
    local value = token.value

    local tokenWidth = displayWidth(value)

    local tokenStart = currentPosition
    local tokenEnd = currentPosition + tokenWidth - 1

    if tokenEnd >= visibleStart and
       tokenStart <= visibleEnd then

      local skip = math.max(0, visibleStart - tokenStart)
      local shown = unicode.sub(value, skip + 1)

      local remaining =
        visibleEnd - math.max(tokenStart, visibleStart) + 1

      if displayWidth(shown) > remaining then
        shown = unicode.wtrunc(shown, remaining)
      end

      local drawX =
        x + math.max(tokenStart, visibleStart) - visibleStart

      if shown ~= "" then
        writeAt(drawX, y, shown, token.color, nil)
      end
    end

    currentPosition = tokenEnd + 1
  end
end

-- =========================================================
-- ОТРИСОВКА СТРОК
-- =========================================================

local function drawLine(index)
  local visibleRow = index - scrollY

  if visibleRow < 1 or visibleRow > contentHeight then
    return
  end

  local y = areaY + visibleRow - 1
  local current = index == cursorY

  setBackground(current and
    COLORS.currentLine or COLORS.background)

  gpu.fill(areaX, y, areaW, 1, " ")

  setBackground(COLORS.gutter)

  setColor(current and
    COLORS.headerText or COLORS.lineNumber)

  local number = tostring(index)

  number = text.padLeft(
    number,
    math.max(1, gutterWidth - 1)
  )

  gpu.set(areaX, y, number .. " ")

  setBackground(current and
    COLORS.currentLine or COLORS.background)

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

  local info = " " .. fileName ..
    (dirty and " * " or " ")

  local lang = " " .. language:upper() .. " "

  gpu.set(areaX, areaY - 1, title)

  local infoWidth =
    displayWidth(info) + displayWidth(lang)

  local infoX = areaX + areaW - infoWidth

  if infoX > areaX + displayWidth(title) then
    gpu.set(infoX, areaY - 1, info)

    gpu.set(
      infoX + displayWidth(info),
      areaY - 1,
      lang
    )
  end
end

-- =========================================================
-- СТАТУСНАЯ ПАНЕЛЬ
-- =========================================================

local function drawStatus()
  local y = areaY + contentHeight

  setBackground(COLORS.status)
  setColor(COLORS.statusText)

  gpu.fill(areaX, y, areaW, 1, " ")

  local state

  if readonly then
    state = " ТОЛЬКО ЧТЕНИЕ "
  elseif dirty then
    state = " ИЗМЕНЕНО "
  else
    state = " СОХРАНЕНО "
  end

  local position = string.format(
    " %d:%d ",
    cursorY,
    cursorX
  )

  local status = statusMessage

  if status == "" then
    status = state .. " | " .. language:upper()
  end

  local available = math.max(
    1,
    areaW - displayWidth(position)
  )

  if displayWidth(status) > available then
    status = unicode.wtrunc(status, available)
  end

  gpu.set(areaX, y, status)

  gpu.set(
    areaX + areaW - displayWidth(position),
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

  local footer =
    " ^S Сохранить  ^W Выход  ^F Поиск  ^K Удалить  ^O Очистить  ^U Отмена "

  if displayWidth(footer) > areaW then
    footer = unicode.wtrunc(footer, areaW)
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

  local cursorVisible =
    cursorY > scrollY and
    cursorY <= scrollY + contentHeight

  if cursorVisible then
    local x, y = cursorPosition()

    local minX = areaX + gutterWidth
    local maxX = areaX + areaW - 1

    if x >= minX and x <= maxX then
      term.setCursor(x, y)
      term.setCursorBlink(true)
    else
      term.setCursorBlink(false)
    end
  else
    term.setCursorBlink(false)
  end

  screenDirty = false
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
    local ok, createReason = fs.makeDirectory(parentPath)

    if not ok then
      setStatus(
        "Ошибка создания каталога: " ..
        tostring(createReason)
      )

      return false
    end
  end

  local file, openReason = io.open(filename, "w")

  if not file then
    setStatus(
      "Ошибка открытия файла: " .. tostring(openReason)
    )

    return false
  end

  local success, writeReason = pcall(function()
    for i = 1, #buffer do
      local result, reason = file:write(buffer[i])

      if result == nil then
        error(reason or "ошибка записи")
      end

      if i < #buffer then
        result, reason = file:write("\n")

        if result == nil then
          error(reason or "ошибка записи перевода строки")
        end
      end
    end
  end)

  local closeSuccess, closeResult, closeReason =
    pcall(function()
      return file:close()
    end)

  if not success then
    setStatus("Ошибка записи: " .. tostring(writeReason))
    return false
  end

  if not closeSuccess then
    setStatus(
      "Ошибка закрытия файла: " .. tostring(closeResult)
    )

    return false
  end

  if closeResult == nil and closeReason then
    setStatus(
      "Ошибка закрытия файла: " .. tostring(closeReason)
    )

    return false
  end

  dirty = false
  undoStack = {}

  statusMessage = ""
  invalidate()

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
    cursorX = lineLength(line()) + 1
  end

  ensureCursorVisible()
  invalidate()
end

local function moveRight()
  if cursorX <= lineLength(line()) then
    cursorX = cursorX + 1

  elseif cursorY < #buffer then
    cursorY = cursorY + 1
    cursorX = 1
  end

  ensureCursorVisible()
  invalidate()
end

local function moveUp()
  cursorY = math.max(1, cursorY - 1)
  clampCursor()
  ensureCursorVisible()
  invalidate()
end

local function moveDown()
  cursorY = math.min(#buffer, cursorY + 1)
  clampCursor()
  ensureCursorVisible()
  invalidate()
end

local function moveHome()
  cursorX = 1
  ensureCursorVisible()
  invalidate()
end

local function moveEnd()
  cursorX = lineLength(line()) + 1
  ensureCursorVisible()
  invalidate()
end

-- =========================================================
-- ВСТАВКА ТЕКСТА
-- =========================================================

local function insertText(value)
  if readonly or type(value) ~= "string" or value == "" then
    return
  end

  value = value:gsub("\r\n", "\n")
  value = value:gsub("\r", "\n")

  if value:find("\n", 1, true) then
    local parts = {}

    for part in (value .. "\n"):gmatch("(.-)\n") do
      parts[#parts + 1] = part
    end

    if #parts > 1 then
      saveUndo()

      local current = line()

      local before = prefix(current, cursorX - 1)
      local after = suffix(current, cursorX)

      buffer[cursorY] = before .. parts[1]

      for i = 2, #parts - 1 do
        table.insert(
          buffer,
          cursorY + i - 1,
          parts[i]
        )
      end

      table.insert(
        buffer,
        cursorY + #parts - 1,
        parts[#parts] .. after
      )

      cursorY = cursorY + #parts - 1
      cursorX = lineLength(parts[#parts]) + 1

      dirty = true
      ensureCursorVisible()
      invalidate()

      return
    end
  end

  saveUndo()

  local current = line()

  local before = prefix(current, cursorX - 1)
  local after = suffix(current, cursorX)

  buffer[cursorY] = before .. value .. after

  cursorX = cursorX + lineLength(value)

  dirty = true
  ensureCursorVisible()
  invalidate()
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

  local before = prefix(current, cursorX - 1)
  local after = suffix(current, cursorX)

  buffer[cursorY] = before

  table.insert(buffer, cursorY + 1, after)

  cursorY = cursorY + 1
  cursorX = 1

  dirty = true
  ensureCursorVisible()
  invalidate()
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

    local before = prefix(current, cursorX - 2)
    local after = suffix(current, cursorX)

    buffer[cursorY] = before .. after

    cursorX = cursorX - 1
    dirty = true

  elseif cursorY > 1 then
    saveUndo()

    local previousLength = lineLength(buffer[cursorY - 1])

    buffer[cursorY - 1] =
      buffer[cursorY - 1] .. buffer[cursorY]

    table.remove(buffer, cursorY)

    cursorY = cursorY - 1
    cursorX = previousLength + 1

    dirty = true
  end

  ensureCursorVisible()
  invalidate()
end

-- =========================================================
-- УДАЛЕНИЕ СИМВОЛА
-- =========================================================

local function deleteCharacter()
  if readonly then
    return
  end

  if cursorX <= lineLength(line()) then
    saveUndo()

    local current = line()

    local before = prefix(current, cursorX - 1)
    local after = suffix(current, cursorX + 1)

    buffer[cursorY] = before .. after

    dirty = true

  elseif cursorY < #buffer then
    saveUndo()

    buffer[cursorY] =
      buffer[cursorY] .. buffer[cursorY + 1]

    table.remove(buffer, cursorY + 1)

    dirty = true
  end

  ensureCursorVisible()
  invalidate()
end

-- =========================================================
-- УДАЛЕНИЕ СТРОКИ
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
  ensureCursorVisible()

  dirty = true
  setStatus("Строка удалена.")
end

-- =========================================================
-- ОЧИСТКА ФАЙЛА
-- =========================================================

local function clearFile()
  if readonly then
    return
  end

  saveUndo()

  buffer = {""}

  cursorX = 1
  cursorY = 1

  scrollX = 0
  scrollY = 0

  dirty = true

  setStatus("Содержимое файла очищено.")
end

-- =========================================================
-- ВСТАВКА ИЗ БУФЕРА ОБМЕНА
-- =========================================================

local function pasteClipboard(value)
  if readonly or type(value) ~= "string" then
    return
  end

  insertText(value)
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

    local byteStart = charToByte(
      buffer[row],
      searchStart
    )

    local position = buffer[row]:find(
      findText,
      byteStart,
      true
    )

    if position then
      cursorY = row

      cursorX = unicode.len(
        buffer[row]:sub(1, position - 1)
      ) + 1

      lastSearch = findText

      ensureCursorVisible()
      setStatus("Найдено: " .. findText)

      return true
    end
  end

  setStatus("Совпадений не найдено.")

  return false
end

-- =========================================================
-- ПРЕОБРАЗОВАНИЕ CTRL-КЛАВИШ
-- =========================================================

local function getControlLetter(char)
  if type(char) ~= "number" then
    return nil
  end

  if char >= 1 and char <= 26 then
    return string.char(char + 96)
  end

  if char >= 65 and char <= 90 then
    return string.char(char + 32)
  end

  if char >= 97 and char <= 122 then
    return string.char(char)
  end

  return nil
end

-- =========================================================
-- ПОЛУЧЕНИЕ СИМВОЛА С КЛАВИАТУРЫ
-- =========================================================

local function getTypedCharacter(char)
  if type(char) ~= "number" or char <= 0 then
    return nil
  end

  if keyboard.isControl(char) then
    return nil
  end

  local success, result = pcall(unicode.char, char)

  if not success or type(result) ~= "string" then
    return nil
  end

  return result
end

-- =========================================================
-- ВВОД ПОИСКОВОГО ЗАПРОСА
-- =========================================================

local function searchPrompt()
  local query = findText

  while true do
    redraw()

    local y = areaY + contentHeight

    setBackground(COLORS.status)
    setColor(COLORS.headerText)

    gpu.fill(areaX, y, areaW, 1, " ")

    local prompt = " Поиск: " .. query

    gpu.set(
      areaX,
      y,
      unicode.wtrunc(prompt, areaW)
    )

    local cursor = math.min(
      areaW,
      displayWidth(prompt) + 1
    )

    term.setCursor(areaX + cursor - 1, y)
    term.setCursorBlink(true)

    local eventName, address, a, b = event.pull()

    if eventName == "clipboard" and
      address == term.keyboard() then

      query = query .. tostring(a or "")

    elseif eventName == "key_down" and
      address == term.keyboard() then

      local char = a
      local code = b

      if code == keyboard.keys.enter then
        findText = query
        findNext()
        return

      elseif code == keyboard.keys.esc then
        invalidate()
        return

      elseif code == keyboard.keys.back then
        query = unicode.sub(query, 1, -2)

      else
        local typed = getTypedCharacter(char)

        if typed then
          query = query .. typed
        end
      end
    end
  end
end

-- =========================================================
-- ВЫХОД И ПРОВЕРКА ИЗМЕНЕНИЙ
-- =========================================================

local function closeEditor()
  if dirty and not readonly then
    setStatus("Несохранённые изменения! Сохранить? Y/N")

    while true do
      redraw()

      local eventName, address, char, code =
        event.pull("key_down")

      if address == term.keyboard() then
        local key = getControlLetter(char)

        if char == string.byte("y") or
           char == string.byte("Y") or key == "y" then

          if saveFile() then
            running = false
          end

          return

        elseif char == string.byte("n") or
               char == string.byte("N") or key == "n" then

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
  local key = getControlLetter(char)

  if control then
    if key == "s" then
      saveFile()

    elseif key == "w" then
      closeEditor()

    elseif key == "f" then
      searchPrompt()

    elseif key == "g" then
      if lastSearch ~= "" then
        findText = lastSearch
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

    elseif key == "o" then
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

  elseif code == keyboard.keys["end"] or
         code == keyboard.keys.ende then
    moveEnd()

  elseif code == keyboard.keys.pageUp then
    cursorY = math.max(1, cursorY - contentHeight)
    clampCursor()
    ensureCursorVisible()
    invalidate()

  elseif code == keyboard.keys.pageDown then
    cursorY = math.min(#buffer, cursorY + contentHeight)
    clampCursor()
    ensureCursorVisible()
    invalidate()

  elseif code == keyboard.keys.back then
    backspace()

  elseif code == keyboard.keys.delete then
    deleteCharacter()

  elseif code == keyboard.keys.enter then
    insertNewLine()

  elseif code == keyboard.keys.tab then
    insertText("  ")

  else
    local typed = getTypedCharacter(char)

    if typed then
      insertText(typed)
    end
  end
end

-- =========================================================
-- РАЗМЕРЫ ТЕРМИНАЛА
-- =========================================================

local function updateArea()
  areaX, areaY, areaW, areaH = term.getGlobalArea()

  if not areaX or not areaY or
     not areaW or not areaH then
    return false
  end

  if areaW < 20 or areaH < 5 then
    return false
  end

  gutterWidth = math.max(
    4,
    #tostring(#buffer) + 2
  )

  contentHeight = math.max(1, areaH - 3)

  clampCursor()

  scrollY = math.min(
    scrollY,
    math.max(0, #buffer - contentHeight)
  )

  return true
end

-- =========================================================
-- ЗАГРУЗКА ФАЙЛА
-- =========================================================

local function loadFile()
  local file, openReason = io.open(filename, "r")

  if not file then
    if fs.exists(filename) then
      return false, openReason
    end

    buffer = {""}
    dirty = false

    return true
  end

  local readSuccess, content = pcall(function()
    return file:read("*a")
  end)

  local closeSuccess, closeResult, closeReason =
    pcall(function()
      return file:close()
    end)

  if not readSuccess then
    return false, content
  end

  if not closeSuccess then
    return false, closeResult
  end

  if closeResult == nil and closeReason then
    return false, closeReason
  end

  if type(content) ~= "string" then
    return false, "не удалось прочитать содержимое файла"
  end

  content = content:gsub("\r\n", "\n")
  content = content:gsub("\r", "\n")

  buffer = {}

  local start = 1

  while true do
    local position = content:find("\n", start, true)

    if not position then
      buffer[#buffer + 1] = content:sub(start)
      break
    end

    buffer[#buffer + 1] =
      content:sub(start, position - 1)

    start = position + 1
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
-- ЗАЩИТА ОТ ПОВТОРНОГО CTRL + K
-- =========================================================

local heldKeys = {}

local function isKeyRepeat(code)
  if code == nil then
    return false
  end

  if heldKeys[code] then
    return true
  end

  heldKeys[code] = true
  return false
end

local function releaseKey(code)
  if code ~= nil then
    heldKeys[code] = nil
  end
end

-- =========================================================
-- ЗАПУСК РЕДАКТОРА
-- =========================================================

local oldForeground = gpu.getForeground()
local oldBackground = gpu.getBackground()

local function finish()
  pcall(term.setCursor, 1, 1)
  pcall(term.setCursorBlink, true)

  if oldForeground then
    pcall(gpu.setForeground, oldForeground)
  end

  if oldBackground then
    pcall(gpu.setBackground, oldBackground)
  end

  pcall(term.clear)
end

local success, editorError = pcall(function()
  if not updateArea() then
    error("размер терминала слишком мал.")
  end

  setBackground(COLORS.background)
  setColor(COLORS.foreground)

  term.setCursorBlink(false)
  term.clear()

  while running do
    if screenDirty then
      redraw()
    end

    local eventName, address, a, b, c = event.pull()

    -- Клавиатура.
    if eventName == "key_down" and
      address == term.keyboard() then

      local key = getControlLetter(a)
      local repeated = false

      if keyboard.isControlDown() and key == "k" then
        repeated = isKeyRepeat(b)
      end

      if not repeated then
        onKeyDown(a, b)
      end

    -- Отпускание клавиши.
    elseif eventName == "key_up" and
      address == term.keyboard() then

      releaseKey(b)

    -- Вставка текста из буфера обмена.
    elseif eventName == "clipboard" and
      address == term.keyboard() then

      if not readonly then
        pasteClipboard(tostring(a or ""))
      end

    -- Колёсико мыши.
    elseif eventName == "scroll" and
      address == term.screen() then

      local scrollAmount = tonumber(c) or 0

      while true do
        local nextEvent, nextAddress, nextX, nextY, nextDirection =
          event.pull(0, "scroll")

        if nextEvent ~= "scroll" then
          break
        end

        if nextAddress == term.screen() then
          scrollAmount = scrollAmount +
            (tonumber(nextDirection) or 0)
        end
      end

      if scrollAmount ~= 0 then
        local oldScrollY = scrollY

        scrollY = math.max(
          0,
          math.min(
            math.max(0, #buffer - contentHeight),
            scrollY - scrollAmount * 3
          )
        )

        if oldScrollY ~= scrollY then
          invalidate()
        end
      end

    -- Нажатие мышью.
    elseif eventName == "touch" and
      address == term.screen() then

      -- Средняя кнопка мыши.
      if c == 2 then
        -- Не перемещаем курсор.
        -- Вставка произойдёт при получении clipboard.

      else
        local x = a - areaX + 1
        local y = b - areaY + 1

        if y >= 1 and y <= contentHeight then
          cursorY = y + scrollY

          if x > gutterWidth then
            local targetDisplayX =
              x - gutterWidth + scrollX

            local current = line()

            cursorX = 1

            while cursorX <= lineLength(current) do
              local width = displayWidth(
                prefix(current, cursorX)
              )

              if width >= targetDisplayX then
                break
              end

              cursorX = cursorX + 1
            end
          else
            cursorX = 1
          end

          clampCursor()
          ensureCursorVisible()
          invalidate()
        end
      end

    -- Перемещение мыши с зажатой кнопкой.
    elseif eventName == "drag" and
      address == term.screen() then

      local x = a - areaX + 1
      local y = b - areaY + 1

      if y >= 1 and y <= contentHeight then
        cursorY = y + scrollY

        if x > gutterWidth then
          local targetDisplayX =
            x - gutterWidth + scrollX

          local current = line()

          cursorX = 1

          while cursorX <= lineLength(current) do
            if displayWidth(prefix(current, cursorX)) >=
              targetDisplayX then
              break
            end

            cursorX = cursorX + 1
          end
        else
          cursorX = 1
        end

        clampCursor()
        ensureCursorVisible()
        invalidate()
      end

    -- Изменение размера экрана.
    elseif eventName == "screen_resized" then
      if updateArea() then
        ensureCursorVisible()
        invalidate()
      end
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
