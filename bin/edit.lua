-- =========================================================
-- pcshopOS: EDIT — КОНСОЛЬНЫЙ РЕДАКТОР КОДА
-- =========================================================
-- Версия: 3.2.0
--
-- Управление:
--   Ctrl+S  Сохранить        Ctrl+W  Выйти
--   Ctrl+F  Поиск            Ctrl+G  Следующее совпадение
--   Ctrl+K  Удалить строку   Ctrl+U  Отменить
--   Ctrl+O  Очистить         Ctrl+V  Вставить (буфер клиента)
--   Стрелки / Home / End / PageUp / PageDown
--   Enter — новая строка (с авто-отступом), Tab — 2 пробела
--   Колесо мыши — прокрутка без движения курсора
--   ЛКМ / перетаскивание — установка курсора
--
-- Примечания:
--   * Табы при загрузке/вставке заменяются на 2 пробела.
--   * Управляющие символы (кроме \n) вырезаются.
--   * Блочные комментарии подсвечиваются в пределах строки.
-- =========================================================

local fs       = require("filesystem")
local keyboard = require("keyboard")
local shell    = require("shell")
local term     = require("term")
local unicode  = require("unicode")
local event    = require("event")

local VERSION = "3.2.0"

-- =========================================================
-- ПРОВЕРКА ТЕРМИНАЛА И АРГУМЕНТЫ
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

local args, options = shell.parse(...)
options = options or {}

if options.h or options.help then
  io.write([[
Использование:
  edit [ОПЦИИ] <ФАЙЛ>

Опции:
  -h, --help       Показать справку.
  -v, --version    Показать версию.
  -r               Открыть только для чтения.

Горячие клавиши:
  Ctrl+S  Сохранить       Ctrl+W  Выйти
  Ctrl+F  Поиск           Ctrl+G  Следующее совпадение
  Ctrl+K  Удалить строку  Ctrl+U  Отменить
  Ctrl+O  Очистить        Ctrl+V  Вставить

Поддерживаемые языки: Lua, JSON, JavaScript, текст.
]])
  return 0
end

if options.v or options.version then
  io.write("pcshopOS EDIT, версия ", VERSION, "\n")
  return 0
end

if #args == 0 then
  io.stderr:write("Использование: edit <имя_файла>\n")
  return 1
end

local filename   = shell.resolve(args[1])
local parentPath = fs.path(filename)

if fs.exists(parentPath) and not fs.isDirectory(parentPath) then
  io.stderr:write("edit: родительский путь не является каталогом.\n")
  return 1
end

if fs.isDirectory(filename) then
  io.stderr:write("edit: указанный путь является каталогом.\n")
  return 1
end

local readonly = options.r and true or false
local fileSystem = fs.get(filename)

if fileSystem and fileSystem.isReadOnly() then
  readonly = true
end

if not fs.exists(filename) and readonly then
  io.stderr:write("edit: файловая система доступна только для чтения.\n")
  return 1
end

-- =========================================================
-- ЦВЕТОВАЯ ПАЛИТРА
-- =========================================================

local COLORS = {
  background   = 0x10141D,
  foreground   = 0xD6DEEB,
  header       = 0x182333,
  headerText   = 0x67D9EF,
  gutter       = 0x151D29,
  lineNumber   = 0x62758B,
  currentLine  = 0x233349,
  status       = 0x1B2939,
  statusText   = 0xA9D6E5,
  keyword      = 0xC792EA,
  string       = 0xC3E88D,
  number       = 0xF78C6C,
  comment      = 0x637777,
  functionName = 0x82AAFF,
  operator     = 0x89DDFF,
  boolean      = 0xFFCB6B,
  punctuation  = 0xB0BEC5,
  error        = 0xFF6B6B
}

-- =========================================================
-- СОСТОЯНИЕ
-- =========================================================

local buffer = {""}

local running      = true
local dirty        = false
local screenDirty  = true
local fullRedraw   = true
local tooSmall     = false
local blinkOn      = false

local cursorX, cursorY = 1, 1
local scrollX, scrollY = 0, 0

local version      = 0   -- счётчик изменений (для корректного dirty/undo)
local savedVersion = 0

local undoStack = {}
local MAX_UNDO  = 50

local findText      = ""
local statusMessage = ""
local language      = "text"

local areaX, areaY, areaW, areaH = 1, 1, 1, 1
local headerY, contentTop, statusY, footerY = 1, 2, 1, 1
local gutterWidth   = 5
local contentHeight = 1
local viewW         = 1

local rowState      = {}   -- кэш отрисованных строк
local prevScrollX   = 0
local prevScrollY   = 0
local lastHeaderKey = nil
local lastStatusKey = nil
local lastFooterKey = nil

local heldKeys = {}

local function invalidate()
  screenDirty = true
end

local function setStatus(message)
  statusMessage = tostring(message or "")
  invalidate()
end

-- =========================================================
-- ЯЗЫК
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
-- КЛАВИШИ (с числовыми fallback — в OpenOS нет keys.esc)
-- =========================================================

local K = keyboard.keys

local KEY = {
  enter    = K.enter    or 0x1C,
  back     = K.back     or 0x0E,
  delete   = K.delete   or 0xD3,
  left     = K.left     or 0xCB,
  right    = K.right    or 0xCD,
  up       = K.up       or 0xC8,
  down     = K.down     or 0xD0,
  home     = K.home     or 0xC7,
  finish   = K["end"]   or 0xCF,
  pageUp   = K.pageUp   or 0xC9,
  pageDown = K.pageDown or 0xD1,
  tab      = K.tab      or 0x0F,
  esc      = K.esc or K.escape or 0x01
}

-- Scancode-хоткеи: работают в любой раскладке.
local CTRL_ACTIONS = {
  s = "save", w = "quit", f = "find", g = "next",
  k = "delline", u = "undo", o = "clear"
}

local SCAN_ACTIONS = {
  [0x1F] = "save",    -- S
  [0x11] = "quit",    -- W
  [0x21] = "find",    -- F
  [0x22] = "next",    -- G
  [0x25] = "delline", -- K
  [0x16] = "undo",    -- U
  [0x18] = "clear"    -- O
}

local KEY_Y = 0x15
local KEY_N = 0x31

-- =========================================================
-- БЫСТРЫЕ UNICODE-ХЕЛПЕРЫ (байтовые, O(n))
-- =========================================================

local function clamp(v, lo, hi)
  return math.max(lo, math.min(hi, v))
end

local function charLen(b)
  if b < 0xC0 then return 1
  elseif b < 0xE0 then return 2
  elseif b < 0xF0 then return 3
  else return 4 end
end

local widthCache = {}

local function charWidthOf(ch)
  local w = widthCache[ch]
  if w == nil then
    local ok, res = pcall(unicode.charWidth, ch)
    w = (ok and type(res) == "number" and res >= 0) and res or 1
    widthCache[ch] = w
  end
  return w
end

local function wlenSafe(s)
  local ok, res = pcall(unicode.wlen, s)
  if ok and type(res) == "number" then return res end
  return #s
end

local function wtruncSafe(s, w)
  local ok, res = pcall(unicode.wtrunc, s, w)
  if ok and type(res) == "string" then return res end
  return s:sub(1, w)
end

local function sanitize(s)
  s = s:gsub("\r\n", "\n"):gsub("\r", "\n")
  s = s:gsub("\t", "  ")
  s = s:gsub("[\0-\8\11-\31\127]", "")
  return s
end

local function line()
  return buffer[cursorY] or ""
end

local function lineLength(value)
  return unicode.len(value or "")
end

local function prefix(value, count)
  return unicode.sub(value or "", 1, count)
end

local function suffix(value, start)
  return unicode.sub(value or "", start)
end

local function charToByte(value, position)
  if position <= 1 then return 1 end
  return #unicode.sub(value, 1, position - 1) + 1
end

local function clampCursor()
  if #buffer == 0 then buffer[1] = "" end
  cursorY = clamp(cursorY, 1, #buffer)
  cursorX = clamp(cursorX, 1, lineLength(line()) + 1)
end

local function cursorDisplayX()
  if cursorX <= 1 then return 1 end
  return wlenSafe(prefix(line(), cursorX - 1)) + 1
end

-- Срезать слева cols колонок; возвращает остаток и реально срезанную ширину.
local function dropColumns(s, cols)
  local i, w, n = 1, 0, #s
  while i <= n and w < cols do
    local b = s:byte(i)
    local l = charLen(b)
    if b < 128 then
      w = w + 1
    else
      w = w + charWidthOf(s:sub(i, i + l - 1))
    end
    i = i + l
  end
  return s:sub(i), w
end

-- Номер символа (1-based), покрывающего колонку target (1-based).
local function charAtColumn(src, target)
  local i, w, ci, n = 1, 0, 1, #src
  while i <= n do
    local b = src:byte(i)
    local l = charLen(b)
    local cw = (b < 128) and 1 or charWidthOf(src:sub(i, i + l - 1))
    if w + cw >= target then return ci end
    w = w + cw
    ci = ci + 1
    i = i + l
  end
  return ci
end

-- =========================================================
-- ПРОКРУТКА
-- =========================================================

local function updateViewport()
  clampCursor()
  scrollY = clamp(scrollY, 0, math.max(0, #buffer - contentHeight))

  local dx = cursorDisplayX()
  if dx <= scrollX then
    scrollX = dx - 1
  elseif dx > scrollX + viewW then
    scrollX = dx - viewW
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
  scrollY = clamp(scrollY, 0, math.max(0, #buffer - contentHeight))

  local dx = cursorDisplayX()
  if dx <= scrollX then
    scrollX = dx - 1
  elseif dx > scrollX + viewW then
    scrollX = dx - viewW
  end
  scrollX = math.max(0, scrollX)
end

-- =========================================================
-- РАЗМЕРЫ ТЕРМИНАЛА
-- =========================================================

local function updateArea()
  local x, y, w, h = term.getGlobalArea()
  areaX, areaY = x or 1, y or 1
  areaW, areaH = w or 1, h or 1

  tooSmall = areaW < 20 or areaH < 5
  if tooSmall then return false end

  headerY       = areaY
  contentTop    = areaY + 1
  contentHeight = math.max(1, areaH - 3)
  statusY       = areaY + areaH - 2
  footerY       = areaY + areaH - 1
  viewW         = math.max(1, areaW - gutterWidth)

  clampCursor()
  scrollY = clamp(scrollY, 0, math.max(0, #buffer - contentHeight))
  return true
end

-- =========================================================
-- ИСТОРИЯ ИЗМЕНЕНИЙ
-- =========================================================

local function changed()
  version = version + 1
  dirty = (version ~= savedVersion)
  invalidate()
end

local function saveUndo()
  local snapshot = {}
  for i = 1, #buffer do
    snapshot[i] = buffer[i]
  end

  undoStack[#undoStack + 1] = {
    buffer = snapshot,
    x = cursorX,
    y = cursorY,
    v = version
  }

  if #undoStack > MAX_UNDO then
    table.remove(undoStack, 1)
  end
end

local function undo()
  local previous = table.remove(undoStack)
  if not previous then return false end

  buffer  = previous.buffer
  cursorX = previous.x
  cursorY = previous.y
  version = previous.v
  dirty   = (version ~= savedVersion)

  clampCursor()
  ensureCursorVisible()
  invalidate()
  return true
end

-- =========================================================
-- КЛЮЧЕВЫЕ СЛОВА
-- =========================================================

local luaKeywords = {
  ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
  ["elseif"] = true, ["end"] = true, ["false"] = true, ["for"] = true,
  ["function"] = true, ["goto"] = true, ["if"] = true, ["in"] = true,
  ["local"] = true, ["nil"] = true, ["not"] = true, ["or"] = true,
  ["repeat"] = true, ["return"] = true, ["then"] = true, ["true"] = true,
  ["until"] = true, ["while"] = true
}

local jsKeywords = {
  ["async"] = true, ["await"] = true, ["break"] = true, ["case"] = true,
  ["catch"] = true, ["class"] = true, ["const"] = true, ["continue"] = true,
  ["debugger"] = true, ["default"] = true, ["delete"] = true, ["do"] = true,
  ["else"] = true, ["export"] = true, ["extends"] = true, ["false"] = true,
  ["finally"] = true, ["for"] = true, ["from"] = true, ["function"] = true,
  ["if"] = true, ["import"] = true, ["in"] = true, ["instanceof"] = true,
  ["let"] = true, ["new"] = true, ["null"] = true, ["of"] = true,
  ["return"] = true, ["static"] = true, ["super"] = true, ["switch"] = true,
  ["this"] = true, ["throw"] = true, ["true"] = true, ["try"] = true,
  ["typeof"] = true, ["undefined"] = true, ["var"] = true, ["void"] = true,
  ["while"] = true, ["yield"] = true
}

local OPS = "=+*/<>!%^~#&|:-"

local function isIdentStartByte(b)
  return (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
      or b == 95 or b == 36
end

local function isIdentByte(b)
  return isIdentStartByte(b) or (b >= 48 and b <= 57)
end

-- =========================================================
-- ТОКЕНИЗАТОР (байтовый, O(n), с кэшем по содержимому строки)
-- =========================================================

local lineCache = setmetatable({}, {__mode = "k"})

local function buildLineData(src)
  local runs = {}
  local C = COLORS
  local lang = language
  local n = #src
  local i = 1

  local function push(text, color, w)
    if text == "" then return end
    local last = runs[#runs]
    if last and last.color == color then
      last.text = last.text .. text
      last.w = last.w + w
    else
      runs[#runs + 1] = {text = text, color = color, w = w}
    end
  end

  while i <= n do
    local b = src:byte(i)

    if b == 32 then
      local j = src:match("^ +()", i)
      push(src:sub(i, j - 1), C.foreground, j - i)
      i = j

    elseif b >= 128 then
      local start, w = i, 0
      while i <= n do
        local bb = src:byte(i)
        if bb >= 128 then
          local l = charLen(bb)
          w = w + charWidthOf(src:sub(i, i + l - 1))
          i = i + l
        elseif isIdentByte(bb) then
          w = w + 1
          i = i + 1
        else
          break
        end
      end
      push(src:sub(start, i - 1), C.foreground, w)

    else
      local two = src:sub(i, i + 1)

      if lang == "lua" and two == "--" then
        local stop = n
        if src:sub(i, i + 3) == "--[[" then
          local e = src:find("]]", i + 4, true)
          if e then stop = e + 1 end
        end
        local text = src:sub(i, stop)
        push(text, C.comment, wlenSafe(text))
        i = stop + 1

      elseif lang == "javascript" and two == "//" then
        local text = src:sub(i)
        push(text, C.comment, wlenSafe(text))
        i = n + 1

      elseif lang == "javascript" and two == "/*" then
        local e = src:find("*/", i + 2, true)
        local stop = e and (e + 1) or n
        local text = src:sub(i, stop)
        push(text, C.comment, wlenSafe(text))
        i = stop + 1

      elseif b == 34 or b == 39 or (lang == "javascript" and b == 96) then
        local j = i + 1
        while j <= n do
          local sb = src:byte(j)
          if sb == 92 then
            local nb = src:byte(j + 1)
            j = j + 1 + (nb and charLen(nb) or 0)
          elseif sb == b then
            j = j + 1
            break
          else
            j = j + (sb >= 128 and charLen(sb) or 1)
          end
        end
        if j > n + 1 then j = n + 1 end
        local text = src:sub(i, j - 1)
        push(text, C.string, wlenSafe(text))
        i = j

      elseif lang == "lua" and two == "[[" then
        local e = src:find("]]", i + 2, true)
        local stop = e and (e + 1) or n
        local text = src:sub(i, stop)
        push(text, C.string, wlenSafe(text))
        i = stop + 1

      elseif b >= 48 and b <= 57 then
        local j = src:match("^[%w%.]+()", i)
        push(src:sub(i, j - 1), C.number, j - i)
        i = j

      elseif isIdentStartByte(b) then
        local j = src:match("^[%a_$][%w_$]*()", i)
        local word = src:sub(i, j - 1)
        local color = C.foreground

        if lang == "lua" and luaKeywords[word] then
          color = C.keyword
        elseif lang == "javascript" and jsKeywords[word] then
          color = C.keyword
        elseif lang == "json" and
          (word == "true" or word == "false" or word == "null") then
          color = C.boolean
        end

        if color == C.foreground and src:match("^%s*%(", j) then
          color = C.functionName
        end

        push(word, color, j - i)
        i = j

      else
        local ch = string.char(b)
        local color = C.punctuation
        if OPS:find(ch, 1, true) then color = C.operator end
        push(ch, color, 1)
        i = i + 1
      end
    end
  end

  return {runs = runs}
end

local function getLineData(src)
  local d = lineCache[src]
  if not d then
    d = buildLineData(src)
    lineCache[src] = d
  end
  return d
end

-- =========================================================
-- ОТРИСОВКА
-- =========================================================

local function drawContentRow(row)
  local index = row + scrollY
  local y = contentTop + row - 1

  local src = nil
  if index <= #buffer then src = buffer[index] end

  local current = (src ~= nil) and (index == cursorY) or false

  local st = rowState[row]
  if st and st.src == src and st.current == current and st.index == index then
    return
  end
  rowState[row] = {src = src, current = current, index = index}

  local bg = current and COLORS.currentLine or COLORS.background
  gpu.setBackground(bg)
  gpu.fill(areaX, y, areaW, 1, " ")
  if src == nil then return end

  gpu.setBackground(COLORS.gutter)
  gpu.setForeground(current and COLORS.headerText or COLORS.lineNumber)

  local num = tostring(index)
  local pad = gutterWidth - 1 - #num
  if pad < 0 then
    num = num:sub(-(gutterWidth - 1))
    pad = 0
  end
  gpu.set(areaX, y, string.rep(" ", pad) .. num .. " ")

  if src == "" then return end
  gpu.setBackground(bg)

  local runs = getLineData(src).runs
  local left  = scrollX + 1
  local right = scrollX + viewW
  local x0    = areaX + gutterWidth
  local col   = 1

  for i = 1, #runs do
    if col > right then break end
    local run = runs[i]
    local runEnd = col + run.w - 1

    if runEnd >= left then
      local text = run.text
      local drawCol = col

      if col < left then
        local dw
        text, dw = dropColumns(text, left - col)
        drawCol = col + dw
      end

      if drawCol <= right then
        local avail = right - drawCol + 1
        if runEnd - drawCol + 1 > avail then
          text = wtruncSafe(text, avail)
        end
        if text ~= "" then
          gpu.setForeground(run.color)
          gpu.set(x0 + drawCol - left, y, text)
        end
      end
    end

    col = runEnd + 1
  end
end

local function drawHeader()
  local name  = fs.name(filename) or filename
  local right = " " .. (readonly and "RO " or "") .. language:upper() .. " "
  local left  = " EDIT " .. name .. (dirty and " *" or "")
  local key   = left .. "|" .. right .. "|" .. areaW

  if key == lastHeaderKey then return end
  lastHeaderKey = key

  gpu.setBackground(COLORS.header)
  gpu.setForeground(COLORS.headerText)
  gpu.fill(areaX, headerY, areaW, 1, " ")

  local rightW = wlenSafe(right)
  left = wtruncSafe(left, math.max(1, areaW - rightW - 1))
  gpu.set(areaX, headerY, left)

  local rx = areaX + areaW - rightW
  if rx > areaX + wlenSafe(left) then
    gpu.set(rx, headerY, right)
  end
end

local function drawStatus()
  local state = readonly and " ТОЛЬКО ЧТЕНИЕ "
             or (dirty and " ИЗМЕНЕНО " or " СОХРАНЕНО ")
  local pos = string.format(" %d:%d ", cursorY, cursorX)
  local msg = statusMessage
  if msg == "" then
    msg = state .. "| " .. language:upper() .. " "
  end

  local posW  = wlenSafe(pos)
  local avail = math.max(1, areaW - posW)
  msg = wtruncSafe(msg, avail)

  local key = msg .. "|" .. pos .. "|" .. areaW
  if key == lastStatusKey then return end
  lastStatusKey = key

  gpu.setBackground(COLORS.status)
  gpu.setForeground(COLORS.statusText)
  gpu.fill(areaX, statusY, areaW, 1, " ")
  gpu.set(areaX, statusY, msg)
  gpu.set(areaX + areaW - posW, statusY, pos)
end

local function drawFooter()
  local key = tostring(areaW)
  if key == lastFooterKey then return end
  lastFooterKey = key

  gpu.setBackground(COLORS.header)
  gpu.setForeground(COLORS.headerText)
  gpu.fill(areaX, footerY, areaW, 1, " ")

  local footer =
    " ^S Сохранить  ^W Выход  ^F Поиск  ^G Далее  ^K Удалить  ^U Отмена  ^O Очистить "
  gpu.set(areaX, footerY, wtruncSafe(footer, areaW))
end

local function drawTooSmall()
  gpu.setBackground(COLORS.background)
  gpu.setForeground(COLORS.error)
  gpu.fill(areaX, areaY, areaW, areaH, " ")
  gpu.set(areaX, areaY, wtruncSafe("Экран слишком мал (мин. 20x5)", areaW))
  if blinkOn then
    term.setCursorBlink(false)
    blinkOn = false
  end
end

local function redraw()
  if tooSmall then
    drawTooSmall()
    screenDirty = false
    fullRedraw = false
    return
  end

  local gw = math.max(4, #tostring(#buffer) + 2)
  if gw ~= gutterWidth then
    gutterWidth = gw
    viewW = math.max(1, areaW - gutterWidth)
    fullRedraw = true
  end

  updateViewport()

  if fullRedraw or scrollX ~= prevScrollX then
    rowState = {}
    lastHeaderKey, lastStatusKey, lastFooterKey = nil, nil, nil
  elseif scrollY ~= prevScrollY then
    -- Быстрая прокрутка: сдвигаем содержимое одним вызовом gpu.copy.
    local dy = scrollY - prevScrollY
    if math.abs(dy) < contentHeight then
      local ok = pcall(gpu.copy, areaX, contentTop, areaW, contentHeight, 0, -dy)
      if ok then
        local ns = {}
        for row = 1, contentHeight do
          local sr = row + dy
          ns[row] = (sr >= 1 and sr <= contentHeight) and rowState[sr] or nil
        end
        rowState = ns
      else
        rowState = {}
      end
    else
      rowState = {}
    end
  end

  drawHeader()
  for row = 1, contentHeight do
    drawContentRow(row)
  end
  drawStatus()
  drawFooter()

  local visible = cursorY > scrollY and cursorY <= scrollY + contentHeight
  if visible then
    local x = areaX + gutterWidth + cursorDisplayX() - scrollX - 1
    local y = contentTop + cursorY - scrollY - 1
    if x >= areaX + gutterWidth and x <= areaX + areaW - 1 then
      -- term.setCursor ждёт координаты ОКНА, а не глобальные.
      term.setCursor(x - areaX + 1, y - areaY + 1)
      if not blinkOn then
        term.setCursorBlink(true)
        blinkOn = true
      end
    elseif blinkOn then
      term.setCursorBlink(false)
      blinkOn = false
    end
  elseif blinkOn then
    term.setCursorBlink(false)
    blinkOn = false
  end

  prevScrollX, prevScrollY = scrollX, scrollY
  fullRedraw = false
  screenDirty = false
end

-- =========================================================
-- ФАЙЛОВЫЕ ОПЕРАЦИИ
-- =========================================================

local function loadFile()
  if not fs.exists(filename) then
    buffer = {""}
    return true
  end

  local file, openReason = io.open(filename, "r")
  if not file then return false, openReason end

  local readOk, content = pcall(file.read, file, "*a")
  local closeOk, closeRes = pcall(file.close, file)

  if not readOk then return false, content end
  if not closeOk or closeRes == nil then
    return false, closeRes or "ошибка закрытия файла"
  end
  if type(content) ~= "string" then
    return false, "не удалось прочитать содержимое файла"
  end

  content = sanitize(content)
  buffer = {}

  local start = 1
  while true do
    local p = content:find("\n", start, true)
    if not p then
      buffer[#buffer + 1] = content:sub(start)
      break
    end
    buffer[#buffer + 1] = content:sub(start, p - 1)
    start = p + 1
  end

  if #buffer == 0 then buffer = {""} end
  return true
end

local function saveFile()
  if readonly then
    setStatus("Ошибка: файл доступен только для чтения.")
    return false
  end

  if not fs.exists(parentPath) then
    local ok, createReason = fs.makeDirectory(parentPath)
    if not ok then
      setStatus("Ошибка создания каталога: " .. tostring(createReason))
      return false
    end
  end

  local file, openReason = io.open(filename, "w")
  if not file then
    setStatus("Ошибка открытия файла: " .. tostring(openReason))
    return false
  end

  local data = table.concat(buffer, "\n")
  local writeOk, writeRes, writeErr = pcall(file.write, file, data)
  local closeOk, closeRes, closeErr = pcall(file.close, file)

  if not writeOk or writeRes == nil then
    setStatus("Ошибка записи: " .. tostring(writeErr or writeRes))
    return false
  end

  if not closeOk or closeRes == nil then
    setStatus("Ошибка закрытия файла: " .. tostring(closeErr or closeRes))
    return false
  end

  savedVersion = version
  dirty = false
  setStatus("Сохранено: " .. (fs.name(filename) or filename))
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
-- РЕДАКТИРОВАНИЕ
-- =========================================================

local function denyReadonly()
  setStatus("Только чтение: изменение запрещено.")
end

local function insertText(value)
  if readonly then denyReadonly() return end
  if type(value) ~= "string" then return end

  value = sanitize(value)
  if value == "" then return end

  saveUndo()

  local current = line()
  local before = prefix(current, cursorX - 1)
  local after  = suffix(current, cursorX)

  if value:find("\n", 1, true) then
    local parts = {}
    for part in (value .. "\n"):gmatch("(.-)\n") do
      parts[#parts + 1] = part
    end

    buffer[cursorY] = before .. parts[1]

    for i = 2, #parts - 1 do
      table.insert(buffer, cursorY + i - 1, parts[i])
    end

    table.insert(buffer, cursorY + #parts - 1, parts[#parts] .. after)

    cursorY = cursorY + #parts - 1
    cursorX = lineLength(parts[#parts]) + 1
  else
    buffer[cursorY] = before .. value .. after
    cursorX = cursorX + lineLength(value)
  end

  changed()
  ensureCursorVisible()
end

local function insertNewLine()
  if readonly then denyReadonly() return end

  saveUndo()

  local current = line()
  local before = prefix(current, cursorX - 1)
  local after  = suffix(current, cursorX)
  local indent = current:match("^ *") or ""

  buffer[cursorY] = before
  table.insert(buffer, cursorY + 1, indent .. after)

  cursorY = cursorY + 1
  cursorX = #indent + 1

  changed()
  ensureCursorVisible()
end

local function backspace()
  if readonly then denyReadonly() return end

  if cursorX > 1 then
    saveUndo()
    local current = line()
    buffer[cursorY] = prefix(current, cursorX - 2) .. suffix(current, cursorX)
    cursorX = cursorX - 1
    changed()
  elseif cursorY > 1 then
    saveUndo()
    local previousLength = lineLength(buffer[cursorY - 1])
    buffer[cursorY - 1] = buffer[cursorY - 1] .. buffer[cursorY]
    table.remove(buffer, cursorY)
    cursorY = cursorY - 1
    cursorX = previousLength + 1
    changed()
  end

  ensureCursorVisible()
  invalidate()
end

local function deleteCharacter()
  if readonly then denyReadonly() return end

  if cursorX <= lineLength(line()) then
    saveUndo()
    local current = line()
    buffer[cursorY] = prefix(current, cursorX - 1) .. suffix(current, cursorX + 1)
    changed()
  elseif cursorY < #buffer then
    saveUndo()
    buffer[cursorY] = buffer[cursorY] .. buffer[cursorY + 1]
    table.remove(buffer, cursorY + 1)
    changed()
  end

  ensureCursorVisible()
  invalidate()
end

local function deleteLine()
  if readonly then denyReadonly() return end

  saveUndo()
  table.remove(buffer, cursorY)
  if #buffer == 0 then buffer[1] = "" end

  clampCursor()
  changed()
  ensureCursorVisible()
  setStatus("Строка удалена.")
end

local function clearFile()
  if readonly then denyReadonly() return end

  saveUndo()
  buffer = {""}
  cursorX, cursorY = 1, 1
  scrollX, scrollY = 0, 0

  changed()
  setStatus("Содержимое файла очищено.")
end

-- =========================================================
-- ПОИСК
-- =========================================================

local function findNext()
  if findText == "" then return false end

  local n = #buffer
  for offset = 0, n - 1 do
    local row = ((cursorY - 1 + offset) % n) + 1
    -- Стартуем ПОСЛЕ курсора, иначе Ctrl+G находит то же место.
    local startChar = (offset == 0) and (cursorX + 1) or 1
    local src = buffer[row]
    local byteStart = charToByte(src, startChar)
    local position = src:find(findText, byteStart, true)

    if position then
      cursorY = row
      cursorX = unicode.len(src:sub(1, position - 1)) + 1
      ensureCursorVisible()
      setStatus("Найдено: " .. findText)
      return true
    end
  end

  setStatus("Совпадений не найдено.")
  return false
end

-- =========================================================
-- СТРОКА ВВОДА (промпт) — рисуется только одна строка
-- =========================================================

local function drawPrompt(text)
  if tooSmall then return end

  local shown = wtruncSafe(text, areaW)
  gpu.setBackground(COLORS.status)
  gpu.setForeground(COLORS.headerText)
  gpu.fill(areaX, statusY, areaW, 1, " ")
  gpu.set(areaX, statusY, shown)

  local w = wlenSafe(shown)
  term.setCursor(math.min(areaW, w + 1), statusY - areaY + 1)
  term.setCursorBlink(true)
  blinkOn = true
  lastStatusKey = nil
end

local function isKeyboard(addr)
  local k = term.keyboard()
  return k == nil or addr == k
end

local function isScreen(addr)
  local s = term.screen()
  return s == nil or addr == s
end

local function getTypedCharacter(char)
  if type(char) ~= "number" or char <= 0 then return nil end
  if keyboard.isControl(char) then return nil end
  local ok, result = pcall(unicode.char, char)
  if not ok or type(result) ~= "string" or result == "" then return nil end
  return result
end

local function searchPrompt()
  local query = findText

  local function show()
    drawPrompt(" Поиск: " .. query)
  end
  show()

  while true do
    local e, addr, a, b = event.pull()

    if e == "key_down" and isKeyboard(addr) then
      if b == KEY.enter then
        findText = query
        fullRedraw = true
        invalidate()
        if query ~= "" then findNext() end
        return
      elseif b == KEY.esc then
        fullRedraw = true
        invalidate()
        return
      elseif b == KEY.back then
        query = unicode.sub(query, 1, -2)
        show()
      else
        local typed = getTypedCharacter(a)
        if typed then
          query = query .. typed
          show()
        end
      end

    elseif e == "clipboard" then
      local pasted = sanitize(tostring(a or "")):gsub("\n", " ")
      if pasted ~= "" then
        query = query .. pasted
        show()
      end

    elseif e == "interrupt" then
      fullRedraw = true
      invalidate()
      return

    elseif e == "screen_resized" then
      updateArea()
      fullRedraw = true
      if not tooSmall then redraw() end
      show()
    end
  end
end

-- =========================================================
-- ВЫХОД
-- =========================================================

local function closeEditor()
  if not (dirty and not readonly) then
    running = false
    return
  end

  local prompt = " Сохранить изменения? Y — да, N — нет, Esc — отмена "
  drawPrompt(prompt)

  while true do
    local e, addr, a, b = event.pull()

    if e == "key_down" and isKeyboard(addr) then
      local ch = type(a) == "number" and a or 0
      if ch == 121 or ch == 89 or b == KEY_Y then
        if saveFile() then running = false end
        fullRedraw = true
        invalidate()
        return
      elseif ch == 110 or ch == 78 or b == KEY_N then
        running = false
        return
      elseif b == KEY.esc then
        setStatus("Выход отменён.")
        fullRedraw = true
        invalidate()
        return
      end

    elseif e == "interrupt" then
      setStatus("Выход отменён.")
      fullRedraw = true
      invalidate()
      return

    elseif e == "screen_resized" then
      updateArea()
      fullRedraw = true
      if not tooSmall then redraw() end
      drawPrompt(prompt)
    end
  end
end

-- =========================================================
-- ОБРАБОТКА КЛАВИШ
-- =========================================================

local function getControlLetter(char)
  if type(char) ~= "number" then return nil end
  if char >= 1 and char <= 26 then return string.char(char + 96) end
  if char >= 65 and char <= 90 then return string.char(char + 32) end
  if char >= 97 and char <= 122 then return string.char(char) end
  return nil
end

local function doAction(action)
  if action == "save" then
    saveFile()
  elseif action == "quit" then
    closeEditor()
  elseif action == "find" then
    searchPrompt()
  elseif action == "next" then
    if findText == "" then searchPrompt() else findNext() end
  elseif action == "delline" then
    deleteLine()
  elseif action == "undo" then
    if undo() then
      setStatus("Последнее действие отменено.")
    else
      setStatus("Нет действий для отмены.")
    end
  elseif action == "clear" then
    clearFile()
  end
end

local function handleKey(char, code)
  local repeated = heldKeys[code] == true
  heldKeys[code] = true

  local ctrlDown = keyboard.isControlDown()
  local ctrlChar = (type(char) == "number" and char >= 1 and char <= 26)
    and string.char(char + 96) or nil

  if ctrlDown or ctrlChar then
    local letter = ctrlChar or getControlLetter(char)
    local action = (letter and CTRL_ACTIONS[letter])
      or (code and SCAN_ACTIONS[code])
    -- Автоповтор не должен массово удалять/сохранять/выходить.
    if action and not repeated then
      doAction(action)
    end
    return
  end

  if code == KEY.left then
    moveLeft()
  elseif code == KEY.right then
    moveRight()
  elseif code == KEY.up then
    moveUp()
  elseif code == KEY.down then
    moveDown()
  elseif code == KEY.home then
    moveHome()
  elseif code == KEY.finish then
    moveEnd()
  elseif code == KEY.pageUp then
    cursorY = math.max(1, cursorY - contentHeight)
    clampCursor()
    ensureCursorVisible()
    invalidate()
  elseif code == KEY.pageDown then
    cursorY = math.min(#buffer, cursorY + contentHeight)
    clampCursor()
    ensureCursorVisible()
    invalidate()
  elseif code == KEY.back then
    backspace()
  elseif code == KEY.delete then
    deleteCharacter()
  elseif code == KEY.enter then
    insertNewLine()
  elseif code == KEY.tab then
    insertText("  ")
  else
    local typed = getTypedCharacter(char)
    if typed then insertText(typed) end
  end
end

local function placeCursor(gx, gy)
  if tooSmall then return end

  local row = gy - contentTop + 1
  if row < 1 or row > contentHeight then return end

  local index = row + scrollY
  if index > #buffer then return end

  cursorY = index
  local col = gx - areaX + 1

  if col > gutterWidth then
    cursorX = charAtColumn(buffer[index], col - gutterWidth + scrollX)
  else
    cursorX = 1
  end

  clampCursor()
  ensureCursorVisible()
  invalidate()
end

-- =========================================================
-- ЗАГРУЗКА
-- =========================================================

local loaded, loadReason = loadFile()

if not loaded then
  io.stderr:write("edit: ошибка чтения файла: ", tostring(loadReason), "\n")
  return 1
end

if not fs.exists(filename) then
  setStatus("Новый файл: " .. (fs.name(filename) or filename))
end

-- =========================================================
-- ГЛАВНЫЙ ЦИКЛ
-- =========================================================

local oldForeground = gpu.getForeground()
local oldBackground = gpu.getBackground()

local function finish()
  pcall(term.setCursorBlink, true)
  pcall(term.setCursor, 1, 1)
  if oldForeground then pcall(gpu.setForeground, oldForeground) end
  if oldBackground then pcall(gpu.setBackground, oldBackground) end
  pcall(term.clear)
end

local function main()
  if not updateArea() then
    error("размер терминала слишком мал (минимум 20x5).")
  end

  gpu.setBackground(COLORS.background)
  gpu.setForeground(COLORS.foreground)
  term.setCursorBlink(false)
  blinkOn = false
  term.clear()

  fullRedraw = true
  invalidate()

  while running do
    if screenDirty then redraw() end

    local e, addr, a, b, c = event.pull()

    if e == "key_down" and isKeyboard(addr) then
      handleKey(a, b)

    elseif e == "key_up" and isKeyboard(addr) then
      heldKeys[b] = nil

    elseif e == "clipboard" then
      -- Ctrl+V / средняя кнопка: клиент сам шлёт это событие.
      if not readonly then
        insertText(tostring(a or ""))
      end

    elseif e == "scroll" and isScreen(addr) and not tooSmall then
      local dir = tonumber(c) or 0
      if dir ~= 0 then
        local old = scrollY
        scrollY = clamp(
          scrollY - dir * 3,
          0, math.max(0, #buffer - contentHeight)
        )
        if scrollY ~= old then invalidate() end
      end

    elseif (e == "touch" or e == "drag") and isScreen(addr) then
      if c ~= 2 then
        placeCursor(a, b)
      end

    elseif e == "screen_resized" then
      updateArea()
      fullRedraw = true
      invalidate()

    elseif e == "interrupt" then
      closeEditor()
    end
  end
end

local handler = (debug and debug.traceback) or tostring
local success, editorError = xpcall(main, handler)

finish()

if not success then
  io.stderr:write("edit: внутренняя ошибка редактора: ",
    tostring(editorError), "\n")
  return 1
end

return 0
