
--[[
  pcshopOS
  Модуль обработки управляющих последовательностей VT100 / ANSI.

  Возможности:
  - Управление цветами текста и фона.
  - Инверсия цветов.
  - Мигание текста.
  - Сохранение и восстановление позиции курсора.
  - Сохранение и восстановление атрибутов терминала.
  - Динамическая загрузка дополнительных правил.

  Совместимость: OpenComputers / OpenOS
]]

local rules = {}
local vt100 = {rules = rules}
local full = false

local unpack = table.unpack or unpack

-- Стандартная цветовая палитра ANSI.
local colors = {
  [0] = 0x000000, -- Черный
  [1] = 0xAA0000, -- Красный
  [2] = 0x00AA00, -- Зеленый
  [3] = 0xAA5500, -- Желтый
  [4] = 0x0000AA, -- Синий
  [5] = 0xAA00AA, -- Пурпурный
  [6] = 0x00AAAA, -- Голубой
  [7] = 0xAAAAAA, -- Светло-серый

  -- Яркие цвета.
  [8]  = 0x555555, -- Темно-серый
  [9]  = 0xFF5555, -- Светло-красный
  [10] = 0x55FF55, -- Светло-зеленый
  [11] = 0xFFFF55, -- Светло-желтый
  [12] = 0x5555FF, -- Светло-синий
  [13] = 0xFF55FF, -- Светло-пурпурный
  [14] = 0x55FFFF, -- Светло-голубой
  [15] = 0xFFFFFF  -- Белый
}

-- Цвета терминала по умолчанию.
local DEFAULT_FOREGROUND = 0xFFFFFF
local DEFAULT_BACKGROUND = 0x000000

-- Безопасное получение и установка цветов GPU.
local function set_foreground(window, color)
  if window.flip then
    window.gpu.setBackground(color)
  else
    window.gpu.setForeground(color)
  end
end

local function set_background(window, color)
  if window.flip then
    window.gpu.setForeground(color)
  else
    window.gpu.setBackground(color)
  end
end

-- Включение или отключение инверсии цветов.
local function set_reverse(window, enabled)
  enabled = not not enabled

  if window.flip == enabled then
    return
  end

  local gpu = window.gpu

  local fg, fgPalette = gpu.getForeground()
  local bg, bgPalette = gpu.getBackground()

  gpu.setForeground(bg, bgPalette)
  gpu.setBackground(fg, fgPalette)

  window.flip = enabled
end

-- Сброс всех атрибутов текста.
local function reset_attributes(window)
  set_reverse(window, false)

  window.gpu.setBackground(DEFAULT_BACKGROUND)
  window.gpu.setForeground(DEFAULT_FOREGROUND)

  window.blink = false
end

-- Обработка одного ANSI-кода.
local function process_sgr(window, code)
  local gpu = window.gpu

  -- Пустой параметр означает полный сброс.
  if code == nil or code == 0 then
    reset_attributes(window)
    return
  end

  -- Сброс инверсии.
  if code == 27 then
    set_reverse(window, false)
    return
  end

  -- Включение инверсии.
  if code == 7 then
    set_reverse(window, true)
    return
  end

  -- Управление миганием.
  if code == 5 or code == 6 then
    window.blink = true
    return
  end

  if code == 25 then
    window.blink = false
    return
  end

  -- Возврат стандартного цвета текста.
  if code == 39 then
    set_foreground(window, DEFAULT_FOREGROUND)
    return
  end

  -- Возврат стандартного цвета фона.
  if code == 49 then
    set_background(window, DEFAULT_BACKGROUND)
    return
  end

  -- Цвет текста: 30-37.
  -- Яркий цвет текста: 90-97.
  if code >= 30 and code <= 37 then
    set_foreground(window, colors[code - 30])
    return
  end

  if code >= 90 and code <= 97 then
    set_foreground(window, colors[code - 90 + 8])
    return
  end

  -- Цвет фона: 40-47.
  -- Яркий цвет фона: 100-107.
  if code >= 40 and code <= 47 then
    set_background(window, colors[code - 40])
    return
  end

  if code >= 100 and code <= 107 then
    set_background(window, colors[code - 100 + 8])
    return
  end
end

-- Разбор последовательности изменения атрибутов.
local function process_colors(window, _, number_text)
  if number_text == "" then
    process_sgr(window, 0)
    return
  end

  -- Разбираем параметры через разделитель ";".
  -- Пустые параметры трактуются как код сброса.
  for value in (number_text .. ";"):gmatch("(.-);") do
    local code

    if value == "" then
      code = 0
    else
      code = tonumber(value)
    end

    if code then
      process_sgr(window, code)
    end
  end
end

-- Сохранение и восстановление позиции курсора
-- и атрибутов терминала.
local function save_attributes(window, command, suffix)
  local save = command == "7" or suffix == "s"

  if save then
    window.saved = {
      x = window.x,
      y = window.y,

      background = {window.gpu.getBackground()},
      foreground = {window.gpu.getForeground()},

      flip = window.flip,
      blink = window.blink
    }

    return
  end

  local data = window.saved

  if not data then
    return
  end

  window.x = data.x
  window.y = data.y

  -- Сначала восстанавливаем физические цвета GPU.
  window.gpu.setBackground(unpack(data.background))
  window.gpu.setForeground(unpack(data.foreground))

  window.flip = data.flip
  window.blink = data.blink
end

-- ANSI: ESC [ параметры m
rules[{"%[", "[%d;]*", "m"}] = process_colors

-- ANSI: ESC 7 — сохранить позицию и атрибуты.
-- ANSI: ESC 8 — восстановить позицию и атрибуты.
rules[{"[78]"}] = save_attributes

-- ANSI: ESC [ s — сохранить позицию.
-- ANSI: ESC [ u — восстановить позицию.
rules[{"%[", "[su]"}] = save_attributes

-- Разбор входящего управляющего буфера.
-- Возвращает необработанные символы ESC,
-- если последовательность некорректна.
function vt100.parse(window)
  local buffer = window.output_buffer

  if not buffer or buffer:sub(1, 1) ~= "\27" then
    return ""
  end

  local any_valid = false

  -- Проверяем зарегистрированные правила.
  for rule, action in pairs(rules) do
    local last_index = 1
    local captures = {}

    for _, pattern in ipairs(rule) do
      if last_index >= #buffer then
        any_valid = true
        break
      end

      local si, ei, capture = buffer:find(
        "^(" .. pattern .. ")",
        last_index + 1
      )

      if not si then
        break
      end

      captures[#captures + 1] = capture
      last_index = ei
    end

    -- Найдена полностью корректная последовательность.
    if #captures == #rule then
      action(window, unpack(captures))

      window.output_buffer = buffer:sub(last_index + 1)

      return ""
    end
  end

  -- При необходимости подключаем дополнительные правила.
  if not full then
    full = true

    dofile("/lib/core/full_vt.lua")

    return vt100.parse(window)
  end

  -- Некорректная последовательность.
  if not any_valid then
    window.output_buffer = buffer:sub(2)
    return "\27"
  end

  -- Последовательность еще не завершена.
  return nil
end

return vt100
