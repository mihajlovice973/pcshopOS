
local vt100 = require("vt100")

local rules = vt100.rules

-- Включение и отключение автоматического переноса строк.
-- ESC[7h — включить перенос.
-- ESC[7l — отключить перенос.
rules[{"%[", "%?", "7", "[hl]"}] = function(window, _, _, _, mode)
  window.nowrap = mode == "l"
end

-- Ограничение координат курсора размерами окна.
local function set_cursor(window, x, y)
  window.x = math.max(1, math.min(x, window.width))
  window.y = math.max(1, math.min(y, window.height))
end

-- Перемещение курсора без прокрутки экрана.
-- ESC[nA — вверх.
-- ESC[nB — вниз.
-- ESC[nC — вправо.
-- ESC[nD — влево.
rules[{"%[", "%d*", "[ABCD]"}] = function(window, _, n, direction)
  n = tonumber(n) or 1

  local dx, dy = 0, 0

  if direction == "A" then
    dy = -n
  elseif direction == "B" then
    dy = n
  elseif direction == "C" then
    dx = n
  elseif direction == "D" then
    dx = -n
  end

  set_cursor(window, window.x + dx, window.y + dy)
end

-- Перемещение курсора в указанную позицию.
-- ESC[строка;столбецH
-- ESC[строка;столбецf
-- ESC[;H и ESC[;f — переход в левый верхний угол.
rules[{"%[", "%d*", ";", "%d*", "[Hf]"}] = function(window, _, y, _, x)
  set_cursor(
    window,
    tonumber(x) or 1,
    tonumber(y) or 1
  )
end

-- Перемещение курсора в левый верхний угол.
-- ESC[H
-- ESC[f
rules[{"%[[Hf]"}] = function(window)
  set_cursor(window, 1, 1)
end

-- Очистка текущей строки.
-- ESC[K или ESC[0K — от курсора до конца строки.
-- ESC[1K — от начала строки до курсора.
-- ESC[2K — вся строка.
local function clear_line(window, _, n)
  n = tonumber(n) or 0

  local x = n == 0 and window.x or 1

  local width

  if n == 1 then
    width = window.x
  elseif n == 2 then
    width = window.width
  else
    width = window.width - window.x + 1
  end

  if width <= 0 then
    return
  end

  window.gpu.fill(
    x + window.dx,
    window.y + window.dy,
    width,
    1,
    " "
  )
end

rules[{"%[", "[012]?", "K"}] = clear_line

-- Очистка экрана.
-- ESC[J или ESC[0J — от курсора до конца экрана.
-- ESC[1J — от начала экрана до курсора.
-- ESC[2J — весь экран.
rules[{"%[", "[012]?", "J"}] = function(window, _, n)
  n = tonumber(n) or 0

  -- Сначала очищаем текущую строку.
  clear_line(window, nil, n)

  local y
  local height

  if n == 0 then
    y = window.y + 1
    height = window.height - window.y
  elseif n == 1 then
    y = 1
    height = window.y - 1
  else
    y = 1
    height = window.height
  end

  if height <= 0 then
    return
  end

  window.gpu.fill(
    1 + window.dx,
    y + window.dy,
    window.width,
    height,
    " "
  )
end

-- Запрос позиции курсора.
-- ESC[6n
-- Ответ: ESC[строка;столбецR
rules[{"%[", "6", "n"}] = function(window)
  local response = string.format(
    "%s%s[%d;%dR",
    io.stdin.bufferRead or "",
    string.char(0x1b),
    window.y,
    window.x
  )

  io.stdin.bufferRead = response
end

-- Управление переходом между строками.
-- ESC D — переход на следующую строку.
-- ESC E — переход на следующую строку и в первый столбец.
-- ESC M — переход на предыдущую строку.
rules[{"[DEM]"}] = function(window, _, direction)
  if direction == "D" then
    set_cursor(window, window.x, window.y + 1)

  elseif direction == "E" then
    set_cursor(window, 1, window.y + 1)

  elseif direction == "M" then
    set_cursor(window, window.x, window.y - 1)
  end
end

