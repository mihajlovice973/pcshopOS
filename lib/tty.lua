
--[[
  pcshopOS
  Системный модуль TTY (управление терминалом).

  Назначение:
  - Управление экраном и видеокартой GPU.
  - Управление курсором.
  - Обработка текстового вывода.
  - Обработка клавиатуры.
  - Прокрутка терминала.
  - Поддержка Unicode и широких символов.
  - Обработка управляющих последовательностей VT100.
  - Работа с буфером вывода.

  Совместимость:
  Minecraft OpenComputers
  OpenOS API / Lua 5.2
]]

local unicode = require("unicode")
local event = require("event")
local component = require("component")
local computer = require("computer")

local tty = {}

-- Основное окно терминала.
tty.window = {
  fullscreen = true,
  blink = true,

  dx = 0,
  dy = 0,

  x = 1,
  y = 1,

  output_buffer = ""
}

-- Потоковый интерфейс терминала.
tty.stream = {}

-- Кэш состояния экранов.
local screen_cache = {}

-- Сброс кэша конкретного экрана.
local function screen_reset(gpu, address)
  local screen = address

  if not screen and gpu and type(gpu) == "table" then
    local ok, result = pcall(gpu.getScreen)
    if ok then
      screen = result
    end
  end

  screen_cache[screen or false] = nil
end

-- Обработчик изменения разрешения экрана.
-- Событие screen_resized передает адрес экрана,
-- а не объект GPU.
event.listen("screen_resized", function(address)
  if address then
    screen_cache[address] = nil
  else
    screen_cache = {}
  end
end)

-- Получение размеров рабочей области терминала.
function tty.getViewport()
  local window = tty.window
  local screen = tty.screen()

  if window.fullscreen and screen and not screen_cache[screen] then
    screen_cache[screen] = true

    window.width, window.height = window.gpu.getViewport()
  end

  return
    window.width,
    window.height,
    window.dx,
    window.dy,
    window.x,
    window.y
end

-- Установка размеров рабочей области терминала.
function tty.setViewport(width, height, dx, dy, x, y)
  checkArg(1, width, "number")
  checkArg(2, height, "number")

  local window = tty.window

  dx = dx or 0
  dy = dy or 0
  x = x or 1
  y = y or 1

  window.width = width
  window.height = height

  window.dx = dx
  window.dy = dy

  window.x = x
  window.y = y
end

-- Получение текущей видеокарты.
function tty.gpu()
  return tty.window.gpu
end

-- Очистка терминала.
function tty.clear()
  tty.stream.scroll(math.huge)
  tty.setCursor(1, 1)
end

-- Проверка доступности терминала.
function tty.isAvailable()
  local gpu = tty.gpu()

  return not not (gpu and gpu.getScreen())
end

-- Чтение данных из терминала.
-- Для обычного использования рекомендуется io.read
-- или term.read.
function tty.stream.read()
  local core = require("core/cursor")

  local cursor = core.new(tty.window.cursor)

  -- Передаем курсор окну терминала.
  -- Это необходимо для корректного переноса
  -- широких Unicode-символов.
  tty.window.cursor = cursor

  local ok, result, reason = xpcall(
    core.read,
    debug.traceback,
    cursor
  )

  if not ok or not result then
    pcall(cursor.update, cursor)
  end

  return select(2, assert(ok, result, reason))
end

-- Запись данных в терминал.
-- Для обычного использования рекомендуется io.write
-- или term.write.
function tty.stream:write(value)
  local gpu = tty.gpu()

  if not gpu then
    return
  end

  -- Приводим входные данные к строке.
  value = tostring(value or "")

  if value == "" then
    return
  end

  local window = tty.window

  local cursor = window.cursor or {}

  cursor.sy = cursor.sy or 0
  cursor.tails = cursor.tails or {}

  local beeped = false

  local uptime = computer.uptime
  local last_sleep = uptime()

  -- Добавляем текст в буфер вывода.
  window.output_buffer = window.output_buffer .. value

  while true do
    -- Периодически уступаем процессорное время,
    -- чтобы длительный вывод не блокировал систему.
    if uptime() - last_sleep > 3 then
      os.sleep(0)
      last_sleep = uptime()
    end

    -- Обрабатываем ANSI / VT100.
    local ansi_print = require("vt100").parse(window)

    -- Выполняем необходимую прокрутку
    -- перед обработкой следующего участка текста.
    cursor.sy = cursor.sy + self.scroll()

    -- Если последовательность VT100 еще не завершена,
    -- ожидаем поступления следующих данных.
    if #window.output_buffer == 0 or not ansi_print then
      break
    end

    local x, y = tty.getCursor()

    -- Ищем специальные управляющие символы.
    local _, ei, delim = unicode.sub(
      window.output_buffer,
      1,
      window.width
    ):find("([\27\t\r\n\a\b\v\15])")

    -- Получаем обычный участок текста.
    local segment = ansi_print ..
      (ei and window.output_buffer:sub(1, ei - 1)
      or window.output_buffer)

    if segment ~= "" then
      local gpu_x = x + window.dx
      local gpu_y = y + window.dy

      local tail = ""

      local wlen_needed = unicode.wlen(segment)
      local wlen_remaining = window.width - x + 1

      -- Обрабатываем текст, выходящий за границы окна.
      if wlen_remaining < wlen_needed then
        segment = unicode.wtrunc(
          segment,
          wlen_remaining + 1
        )

        wlen_needed = unicode.wlen(segment)

        tail = wlen_needed < wlen_remaining and " " or ""

        cursor.tails[gpu_y - cursor.sy] = tail

        if not window.nowrap then
          -- Повторно обрабатываем разделитель,
          -- создавая перенос строки.
          ei = #segment
          delim = "\n"
        end
      end

      -- Выводим текст на экран.
      gpu.set(gpu_x, gpu_y, segment .. tail)

      x = x + wlen_needed
    end

    -- Удаляем обработанную часть буфера.
    window.output_buffer = ei
      and window.output_buffer:sub(ei + 1)
      or unicode.sub(window.output_buffer, window.width + 1)

    -- Обрабатываем управляющий символ.
    if delim == "\t" then
      -- Табуляция: переход к следующей позиции табуляции.
      x = ((x - 1) - ((x - 1) % 8)) + 9

    elseif delim == "\r" then
      -- Возврат в начало строки.
      x = 1

    elseif delim == "\n" then
      -- Переход на следующую строку.
      x = 1
      y = y + 1

    elseif delim == "\b" then
      -- Перемещение курсора назад.
      x = x - 1

    elseif delim == "\v" then
      -- Вертикальный переход.
      y = y + 1

    elseif delim == "\a" and not beeped then
      -- Звуковой сигнал.
      computer.beep()
      beeped = true

    elseif delim == "\27" then
      -- Возвращаем ESC в буфер,
      -- чтобы VT100 мог обработать последовательность.
      window.output_buffer = delim .. window.output_buffer
    end

    -- Обновляем положение курсора.
    tty.setCursor(x, y)
  end

  return cursor.sy
end

-- Получение координат курсора.
function tty.getCursor()
  local window = tty.window

  return window.x, window.y
end

-- Установка координат курсора.
function tty.setCursor(x, y)
  checkArg(1, x, "number")
  checkArg(2, y, "number")

  local window = tty.window

  window.x = x
  window.y = y
end

-- Перехват функций GPU.
local gpu_intercept = {}

-- Подключение видеокарты к терминалу.
function tty.bind(gpu)
  checkArg(1, gpu, "table")

  -- Перехватываем GPU только один раз.
  if not gpu_intercept[gpu] then
    gpu_intercept[gpu] = true

    local setr = gpu.setResolution
    local setv = gpu.setViewport

    -- Отслеживание изменения разрешения.
    gpu.setResolution = function(...)
      screen_reset(gpu)

      return setr(...)
    end

    -- Отслеживание изменения области просмотра.
    gpu.setViewport = function(...)
      screen_reset(gpu)

      return setv(...)
    end
  end

  local window = tty.window

  if window.gpu ~= gpu then
    window.gpu = gpu

    -- При смене видеокарты сбрасываем
    -- привязку клавиатуры.
    window.keyboard = nil

    tty.getViewport()
  end

  screen_reset(gpu)
end

-- Получение клавиатуры терминала.
function tty.keyboard()
  local window = tty.window

  -- Возвращаем ранее найденную клавиатуру.
  if window.keyboard then
    return window.keyboard
  end

  -- Получаем системную клавиатуру.
  local system_keyboard =
    component.isAvailable("keyboard")
    and component.keyboard

  system_keyboard = system_keyboard
    and system_keyboard.address
    or "no_system_keyboard"

  local screen = tty.screen()

  if not screen then
    return system_keyboard
  end

  -- Если GPU использует основной экран,
  -- используем основную системную клавиатуру.
  if component.isAvailable("screen")
    and component.screen.address == screen then

    window.keyboard = system_keyboard

  else
    -- Получаем клавиатуры подключенного экрана.
    -- Результат кэшируется, чтобы не вызывать
    -- getKeyboards() при каждом нажатии клавиши.
    local keyboards = component.invoke(
      screen,
      "getKeyboards"
    )

    window.keyboard = keyboards[1] or system_keyboard
  end

  return window.keyboard
end

-- Получение адреса подключенного экрана.
function tty.screen()
  local gpu = tty.gpu()

  if not gpu then
    return nil
  end

  return gpu.getScreen()
end

-- Прокрутка терминала.
function tty.stream.scroll(lines)
  local gpu = tty.gpu()

  if not gpu then
    return 0
  end

  local width, height, dx, dy, x, y = tty.getViewport()

  -- Если количество строк не задано,
  -- определяем необходимость автоматической прокрутки.

  -- Отрицательное значение:
  -- перемещение содержимого вниз.

  -- Положительное значение:
  -- перемещение содержимого вверх.

  if not lines then
    if y < 1 then
      lines = y - 1

    elseif y > height then
      lines = y - height

    else
      return 0
    end
  end

  -- Ограничиваем размер прокрутки.
  lines = math.min(lines, height)
  lines = math.max(lines, -height)

  local abs_lines = math.abs(lines)

  local box_height = height - abs_lines

  local fill_top = dy + 1 +
    (lines < 0 and 0 or box_height)

  -- Перемещаем содержимое экрана.
  gpu.copy(
    dx + 1,
    dy + 1 + math.max(0, lines),
    width,
    box_height,
    0,
    -lines
  )

  -- Очищаем освободившуюся область.
  gpu.fill(
    dx + 1,
    fill_top,
    width,
    abs_lines,
    " "
  )

  -- Возвращаем курсор в допустимую область.
  tty.setCursor(
    x,
    math.max(1, math.min(y, height))
  )

  return lines
end

-- Запрещенные операции для потока терминала.
local function bfd()
  return nil, "tty: недопустимая операция"
end

tty.stream.close = bfd
tty.stream.seek = bfd
tty.stream.handle = "tty"

return tty
