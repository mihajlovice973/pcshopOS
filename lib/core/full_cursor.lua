
local core_cursor = require("core/cursor")
local unicode = require("unicode")
local kb = require("keyboard")
local tty = require("tty")

-- Горизонтальный режим курсора.
core_cursor.horizontal = {}

-- =========================================================
-- Перемещение курсора при нажатии на экран
-- =========================================================

function core_cursor.touch(cursor, gx, gy)
  if cursor.len <= 0 then
    return
  end

  local win = tty.window

  gx = gx - win.dx
  gy = gy - win.dy

  while true do
    local x, y, width = win.x, win.y, win.width

    -- Преобразуем двумерные координаты в линейную позицию.
    local dx = (gy * width + gx) - (y * width + x)

    -- Не допускаем попадания внутрь широкого Unicode-символа.
    if dx == 1 then
      local nextChar = unicode.sub(
        cursor.data,
        cursor.index + 1,
        cursor.index + 1
      )

      if unicode.wlen(nextChar) == 2 then
        dx = 0
      end
    end

    if dx == 0 then
      break
    end

    cursor:move(dx > 0 and 1 or -1)

    -- Если позиция больше не изменяется, прекращаем перемещение.
    if x == win.x and y == win.y then
      break
    end
  end
end

-- =========================================================
-- Автодополнение при помощи Tab
-- =========================================================

function core_cursor.tab(cursor)
  local hints = cursor.hint

  if not hints then
    return
  end

  -- Создаём список вариантов автодополнения.
  if not cursor.cache then
    cursor.cache =
      type(hints) == "table" and hints or
      hints(cursor.data, cursor.index + 1) or
      {}

    cursor.cache.i = -1
  end

  local cache = cursor.cache

  -- Если найден только один вариант, запрашиваем дополнительные
  -- варианты на основе уже подставленного результата.
  if #cache == 1 and cache.i == 0 then
    cursor.cache = hints(cache[1], cursor.index + 1)

    if not cursor.cache then
      return
    end

    cursor.cache.i = -1
    cache = cursor.cache
  end

  -- Shift + Tab переключает варианты в обратном направлении.
  local change = kb.isShiftDown() and -1 or 1

  cache.i = (cache.i + change) % math.max(#cache, 1)

  local nextHint = cache[cache.i + 1]

  if nextHint then
    local tail = unicode.len(cursor.data) - cursor.index

    cursor:move(cursor.len)
    cursor:update(-cursor.len)
    cursor:update(nextHint, -tail)
  end
end

-- =========================================================
-- Горизонтальная прокрутка строки
-- =========================================================

function core_cursor.horizontal:scroll(num, final_index)
  -- Перемещаемся к левому краю видимой области.
  self:move(self.vindex - self.index)

  -- Смещаем виртуальную и логическую позиции.
  self.vindex = self.vindex + num
  self.index = self.index + num

  -- Перерисовываем видимую часть строки.
  self:echo(
    "\0277" ..
    unicode.sub(self.data, self.index + 1) ..
    "\27[K\0278"
  )

  -- Возвращаем курсор к требуемой позиции.
  self:move(final_index - self.index)
end

-- =========================================================
-- Горизонтальное отображение курсора
-- =========================================================

function core_cursor.horizontal:echo(arg, num)
  local w = tty.window

  w.nowrap = self.nowrap

  if arg == "" then
    -- Специальный запрос на проверку необходимости прокрутки.
    local width = w.width

    if w.x >= width then
      -- Учитываем ширину следующего символа.
      local nextChar = unicode.sub(
        self.data,
        self.index + 1,
        self.index + 1
      )

      width = width - math.max(
        unicode.wlen(nextChar) - 1,
        0
      )

      if w.x > width then
        local visible = unicode.sub(
          self.data,
          self.vindex + 1,
          self.index
        )

        local truncated = unicode.wtrunc(
          visible,
          w.x - width + 1
        )

        self:scroll(
          unicode.len(truncated),
          self.index
        )
      end
    end

  elseif arg == kb.keys.left then
    if self.index < self.vindex then
      local remaining = unicode.sub(
        self.data,
        self.index + 1
      )

      w.x = w.x - num + unicode.wlen(
        unicode.sub(
          remaining,
          1,
          self.vindex - self.index
        )
      )

      local current_x = w.x

      self:echo(remaining)

      w.x = current_x
      self.vindex = self.index

      return true
    end

  elseif arg == kb.keys.right then
    w.x = w.x + num

    return self:echo("")
  end

  -- Остальные операции обрабатываются вертикальным курсором.
  return core_cursor.vertical.echo(self, arg, num)
end

-- =========================================================
-- Обновление содержимого курсора
-- =========================================================

function core_cursor.horizontal:update(arg, back)
  if back then
    -- Если нужно вывести текст и вернуть курсор назад,
    -- сначала обновляем содержимое строки.
    self:update(arg, false)

    local x = tty.window.x

    -- Выводим текст без переноса строки.
    self:echo(arg)

    -- Восстанавливаем горизонтальную позицию.
    tty.window.x = x

    -- Возвращаем курсор относительно конца строки.
    self:move(self.len - self.index + back)

    return true

  elseif not arg then
    -- Сброс горизонтального режима.
    self.nowrap = true
    self.clear = "\27[K"
    self.vindex = 0
  end

  return core_cursor.vertical.update(self, arg, back)
end

-- =========================================================
-- Наследование поведения вертикального курсора
-- =========================================================

setmetatable(core_cursor.horizontal, {
  __index = core_cursor.vertical
})
