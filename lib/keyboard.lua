
--[[
  pcshopOS — Библиотека клавиатуры
  --------------------------------
  Управление состоянием клавиш и получение
  информации о нажатиях клавиатуры.

  Возможности:
    keyboard.isKeyDown()       — проверка нажатия клавиши;
    keyboard.isShiftDown()     — проверка Shift;
    keyboard.isControlDown()   — проверка Ctrl;
    keyboard.isAltDown()       — проверка Alt;
    keyboard.isControl()       — проверка управляющего символа.

  Полная таблица клавиш загружается отложенно
  из /lib/core/full_keyboard.lua.

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local keyboard = {
  -- Нажатые символы (Unicode-коды).
  pressedChars = {},

  -- Нажатые аппаратные коды клавиш.
  pressedCodes = {}
}

-------------------------------------------------------------------------------
-- Основные коды клавиш
-------------------------------------------------------------------------------

-- Здесь находятся только клавиши, необходимые
-- на ранних этапах загрузки системы.
--
-- Полная таблица загружается автоматически
-- при первом обращении к отсутствующему элементу.

keyboard.keys = {

  c               = 0x2E,
  d               = 0x20,

  q               = 0x10,
  w               = 0x11,

  back            = 0x0E, -- Backspace
  delete          = 0xD3,

  down            = 0xD0,
  up              = 0xC8,
  left            = 0xCB,
  right           = 0xCD,

  enter           = 0x1C,
  numpadenter     = 0x9C,

  home            = 0xC7,
  ["end"]         = 0xCF,

  pageDown        = 0xD1,

  tab             = 0x0F,
  space           = 0x39,

  lcontrol        = 0x1D,
  rcontrol        = 0x9D,

  lmenu           = 0x38, -- Левый Alt
  rmenu           = 0xB8, -- Правый Alt

  lshift          = 0x2A,
  rshift          = 0x36
}

-------------------------------------------------------------------------------
-- Внутренние функции
-------------------------------------------------------------------------------

-- Проверяет, нажата ли одна из переданных клавиш.
local function isAnyKeyDown(...)
  for i = 1, select("#", ...) do
    local code = select(i, ...)

    if keyboard.pressedCodes[code] then
      return true
    end
  end

  return false
end

-- Получает Unicode-код первого символа строки.
local function getCharacterCode(value)
  if utf8 and utf8.codepoint then
    return utf8.codepoint(value)
  end

  return value:byte()
end

-------------------------------------------------------------------------------
-- Проверка состояния Alt
-------------------------------------------------------------------------------

-- Возвращает true, если нажат левый или правый Alt.

function keyboard.isAltDown()
  return isAnyKeyDown(
    keyboard.keys.lmenu,
    keyboard.keys.rmenu
  )
end

-------------------------------------------------------------------------------
-- Проверка управляющего символа
-------------------------------------------------------------------------------

-- Проверяет, является ли символ управляющим.
--
-- Диапазоны:
--   0x00–0x1F — основные управляющие символы;
--   0x7F–0x9F — дополнительные управляющие символы.

function keyboard.isControl(char)
  return type(char) == "number"
    and (char < 0x20 or (char >= 0x7F and char <= 0x9F))
end

-------------------------------------------------------------------------------
-- Проверка состояния Ctrl
-------------------------------------------------------------------------------

-- Возвращает true, если нажат левый или правый Ctrl.

function keyboard.isControlDown()
  return isAnyKeyDown(
    keyboard.keys.lcontrol,
    keyboard.keys.rcontrol
  )
end

-------------------------------------------------------------------------------
-- Проверка нажатия клавиши
-------------------------------------------------------------------------------

-- Принимает:
--   Строку — символ клавиши;
--   Число — аппаратный код клавиши.
--
-- Примеры:
--   keyboard.isKeyDown("a")
--   keyboard.isKeyDown("A")
--   keyboard.isKeyDown(keyboard.keys.enter)

function keyboard.isKeyDown(charOrCode)
  checkArg(1, charOrCode, "string", "number")

  if type(charOrCode) == "string" then

    if charOrCode == "" then
      return false
    end

    local code = getCharacterCode(charOrCode)

    if not code then
      return false
    end

    return keyboard.pressedChars[code]

  elseif type(charOrCode) == "number" then

    return keyboard.pressedCodes[charOrCode]

  end
end

-------------------------------------------------------------------------------
-- Проверка состояния Shift
-------------------------------------------------------------------------------

-- Возвращает true, если нажат левый или правый Shift.

function keyboard.isShiftDown()
  return isAnyKeyDown(
    keyboard.keys.lshift,
    keyboard.keys.rshift
  )
end

-------------------------------------------------------------------------------
-- Дополнительные проверки модификаторов
-------------------------------------------------------------------------------

-- Проверяет, нажаты ли одновременно Shift и Ctrl.

function keyboard.isShiftControlDown()
  return keyboard.isShiftDown()
    and keyboard.isControlDown()
end

-- Проверяет, нажаты ли одновременно Alt и Ctrl.

function keyboard.isAltControlDown()
  return keyboard.isAltDown()
    and keyboard.isControlDown()
end

-- Проверяет, нажаты ли одновременно Alt и Shift.

function keyboard.isAltShiftDown()
  return keyboard.isAltDown()
    and keyboard.isShiftDown()
end

-------------------------------------------------------------------------------
-- Проверка нескольких клавиш
-------------------------------------------------------------------------------

-- Проверяет, нажата ли хотя бы одна клавиша
-- из переданного списка аппаратных кодов.

function keyboard.isAnyKeyDown(...)
  local count = select("#", ...)

  for i = 1, count do
    local code = select(i, ...)

    checkArg(i, code, "number")

    if keyboard.pressedCodes[code] then
      return true
    end
  end

  return false
end

-------------------------------------------------------------------------------
-- Отложенная загрузка полной таблицы клавиш
-------------------------------------------------------------------------------

-- Загружаем дополнительные коды клавиш
-- только при первом обращении к отсутствующему ключу.
--
-- Это позволяет использовать основные клавиши
-- ещё до полной инициализации системы.

require("package").delay(
  keyboard.keys,
  "/lib/core/full_keyboard.lua"
)

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return keyboard
