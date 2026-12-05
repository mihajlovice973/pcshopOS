
local unicode = require("unicode")
local kb = require("keyboard")
local tty = require("tty")
local text = require("text")
local computer = require("computer")
local keys = kb.keys

local core_cursor = {}

-- =========================================================
-- ВЕРТИКАЛЬНЫЙ РЕЖИМ КУРСОРА
-- =========================================================

core_cursor.vertical = {}

-- =========================================================
-- ПЕРЕМЕЩЕНИЕ КУРСОРА
-- =========================================================

function core_cursor.vertical:move(n)
  local target = math.max(
    math.min(self.index + n, self.len),
    0
  )

  if target == self.index then
    return
  end

  local echoCommand = keys.left
  local from = target + 1
  local to = self.index

  if target > self.index then
    echoCommand = keys.right
    from = to + 1
    to = target
  end

  self.index = target

  -- Определяем визуальную ширину перемещаемого текста.
  local step = unicode.wlen(
    unicode.sub(self.data, from, to)
  )

  self:echo(echoCommand, step)
end

-- =========================================================
-- ОБНОВЛЕНИЕ ТЕКСТА
-- =========================================================

-- Параметр back используется, когда arg вставляется
-- после текущей позиции курсора.

function core_cursor.vertical:update(arg, back)
  if not arg then
    self.tails = {}
    self.data = ""
    self.index = 0
    self.sy = 0
    self.hindex = 0
  end

  local s1 = unicode.sub(self.data, 1, self.index)
  local s2 = unicode.sub(self.data, self.index + 1)

  if type(arg) == "string" then
    if back == false then
      -- Добавление текста в конец строки.
      arg, s2 = arg .. s2, ""
    else
      -- Вставка текста в текущую позицию.
      self.index = self.index + unicode.len(arg)
      self:echo(arg)
    end

    self.data = s1 .. arg

  elseif arg then
    -- Удаление символов.

    local hasTail = arg < 0 or #s2 > 0

    if arg < 0 then
      -- Удаление символов слева от курсора.
      if self.index <= 0 then
        return
      end

      self:move(arg)

      s1 = unicode.sub(
        s1,
        1,
        -1 + arg
      )

    else
      -- Удаление символов справа от курсора.
      if self.index >= self.len then
        return
      end

      s2 = unicode.sub(s2, 1 + arg)
    end

    self.data = s1

    if hasTail then
      self:echo(self.clear)
    end
  end

  -- Пересчитываем длину строки.
  self.len = unicode.len(self.data)

  -- Восстанавливаем необходимое положение курсора.
  self:move(back or 0)

  -- Возвращаем оставшуюся часть строки.
  if #s2 > 0 then
    self:update(
      s2,
      -unicode.len(s2)
    )
  end
end

-- =========================================================
-- ВЫВОД И ОТОБРАЖЕНИЕ КУРСОРА
-- =========================================================

function core_cursor.vertical:echo(arg, num)
  local win = tty.window
  local gpu = win.gpu

  -- Не отображаем курсор, если стандартный ввод
  -- перенаправлен из другого источника.
  if not io.stdin.tty then
    return
  end

  -- Используем поток стандартного ввода терминала,
  -- чтобы курсор отображался именно в нужном терминале.
  local out = io.stdin.stream

  if not gpu then
    return
  end

  win.nowrap = self.nowrap

  if arg == "" then
    -- Специальный запрос проверки прокрутки.

    local width, x, y = win.width, win.x, win.y

    if x > width then
      win.x = ((x - 1) % width) + 1
      win.y = y + math.floor(x / width)

      -- Поток терминала самостоятельно обрабатывает прокрутку.
      out:write("")

      x, y = win.x, win.y
    end

    if x <= 0 or y <= 0 or y > win.height or not gpu then
      return
    end

    return table.pack(
      select(
        2,
        pcall(
          gpu.get,
          x + win.dx,
          y + win.dy
        )
      )
    )

  elseif arg == keys.left then
    -- Перемещение влево.

    local x = win.x - num
    local y = win.y

    while x < 1 do
      x = x + win.width
        - #(self.tails[win.dy + y - self.sy - 1] or "")

      y = y - 1
    end

    win.x, win.y = x, y
    arg = ""

  elseif arg == keys.right then
    -- Перемещение вправо.

    local x = win.x + num
    local y = win.y

    while true do
      local width = win.width
        - #(self.tails[win.dy + y - self.sy] or "")

      if x <= width then
        break
      end

      x = x - width
      y = y + 1
    end

    win.x, win.y = x, y
    arg = ""

  elseif not arg or arg == true then
    -- Мигание курсора.

    local char = self.char_at_cursor

    if (arg == nil and not char)
        or (arg and not self.blinked) then

      char = char or self:echo("")

      if not char[1] then
        return false
      end

      self.blinked = true

      if not arg then
        out:write("\0277")

        char.saved = win.saved

        gpu.setForeground(
          char[4] or char[2],
          not not char[4]
        )

        gpu.setBackground(
          char[5] or char[3],
          not not char[5]
        )
      end

      out:write(
        "\0277\27[7m" ..
        char[1] ..
        "\0278"
      )

    elseif (arg and self.blinked)
        or (arg == false and char) then

      self.blinked = false

      gpu.set(
        win.x + win.dx,
        win.y + win.dy,
        char[1]
      )

      if not arg then
        win.saved = char.saved
        out:write("\0278")
        char = nil
      end
    end

    self.char_at_cursor = char

    return true
  end

  return out:write(arg)
end

-- =========================================================
-- ВЫЧИСЛЕНИЕ ПЕРЕМЕЩЕНИЯ ПО СЛОВАМ
-- =========================================================

-- Определяет смещение влево до начала предыдущего слова.
-- Расчёт учитывает Unicode, а не только байтовые позиции.

local function getWordOffsetLeft(data, index)
  local prefix = unicode.sub(data, 1, index)

  local position = prefix:find("%s[^%s]+%s*$")

  if not position then
    return -index
  end

  local target = unicode.len(
    prefix:sub(1, position)
  )

  return target - index
end

-- Определяет смещение вправо до следующего слова.

local function getWordOffsetRight(data, index, length)
  local suffix = unicode.sub(data, index + 1)

  local position = suffix:find("%s[^%s]")

  if not position then
    return length - index
  end

  local target = index + unicode.len(
    suffix:sub(1, position)
  )

  return target - index
end

-- =========================================================
-- ОБРАБОТКА СОБЫТИЙ
-- =========================================================

function core_cursor.vertical:handle(name, char, code)
  if name == "clipboard" then
    -- Вставка текста из буфера обмена.

    self.cache = nil

    local newline = char:find("\10") or #char

    local printablePrefix = char:sub(1, newline)
    local remainder = char:sub(newline + 1)

    self:update(printablePrefix)
    self:update(remainder, false)

  elseif name == "touch" or name == "drag" then
    -- Перемещение курсора нажатием или перетаскиванием.
    core_cursor.touch(self, char, code)

  elseif name == "interrupted" then
    -- Прерывание текущего ввода.
    self:echo("^C\n")

    return false, name

  elseif name == "key_down" then
    local data = self.data
    local backupCache = self.cache

    -- При изменении строки сбрасываем старые подсказки.
    self.cache = nil

    local ctrl = kb.isControlDown()

    if ctrl and code == keys.d then
      -- Ctrl+D: завершение ввода.

      return

    elseif code == keys.tab then
      -- Tab: автодополнение.
      self.cache = backupCache

      core_cursor.tab(self)

    elseif code == keys.enter
        or code == keys.numpadenter then

      -- Enter: завершение текущей строки.
      self:move(self.len)
      self:update("\n")

    elseif code == keys.up or code == keys.down then
      -- Перемещение по истории команд.

      local newIndex = self.hindex
        + (code == keys.up and 1 or -1)

      if newIndex >= 0 and newIndex <= #self then
        self[self.hindex] = data
        self.hindex = newIndex

        self:move(self.len)
        self:update(-self.len)
        self:update(self[newIndex])
      end

    elseif code == keys.left
        or code == keys.back
        or (code == keys.w and ctrl) then

      -- Стрелка влево, Backspace или Ctrl+W.

      local value

      if ctrl then
        value = getWordOffsetLeft(
          data,
          self.index
        )
      else
        value = -1
      end

      if code == keys.left then
        self:move(value)
      else
        self:update(value)
      end

    elseif code == keys.right then
      -- Стрелка вправо или Ctrl+Right.

      local value

      if ctrl then
        value = getWordOffsetRight(
          data,
          self.index,
          self.len
        )
      else
        value = 1
      end

      self:move(value)

    elseif code == keys.home then
      -- Home: начало строки.
      self:move(-self.len)

    elseif code == keys["end"] then
      -- End: конец строки.
      self:move(self.len)

    elseif code == keys.delete then
      -- Delete: удаление символа справа.
      self:update(1)

    elseif type(char) == "number" and char >= 32 then
      -- Ввод печатного символа.
      self:update(unicode.char(char))

    else
      -- Игнорируемые клавиши не должны сбрасывать подсказки.
      self.cache = backupCache
    end
  end

  return true
end

-- =========================================================
-- ОЧИСТКА ТЕРМИНАЛА
-- =========================================================

core_cursor.vertical.clear = "\27[J"

-- =========================================================
-- СОЗДАНИЕ ЭКЗЕМПЛЯРА КУРСОРА
-- =========================================================

function core_cursor.new(base, index)
  -- Если базовый объект содержит собственные методы,
  -- они имеют приоритет над методами вертикального курсора.
  base = base or {}

  base.super = base.super or index or core_cursor.vertical

  setmetatable(
    base,
    getmetatable(base) or {
      __index = base.super
    }
  )

  -- Инициализируем состояние курсора.
  if not base.data then
    base:update()
  end

  return base
end

-- =========================================================
-- ЧТЕНИЕ ВВОДА ИЗ ТЕРМИНАЛА
-- =========================================================

function core_cursor.read(cursor)
  -- Восстанавливаем текст, оставшийся после предыдущего ввода.
  local last = cursor.next or ""

  cursor.next = nil

  if #last > 0 then
    cursor:handle("clipboard", last)
  end

  -- Проверка источников событий.
  local addressCheck = {
    key_down = tty.keyboard,
    clipboard = tty.keyboard,
    touch = tty.screen,
    drag = tty.screen,
    drop = tty.screen
  }

  while true do
    -- Проверяем наличие завершённой строки.
    local nextLine = cursor.data:find("\10")

    if nextLine then
      local result = cursor.data:sub(1, nextLine)
      local overflow = cursor.data:sub(nextLine + 1)

      -- Сохраняем команду в истории.
      local history = text.trim(result)

      if history ~= "" and history ~= cursor[1] then
        table.insert(cursor, 1, history)

        -- Ограничиваем размер истории.
        local historySize = tonumber(
          os.getenv("HISTSIZE")
        ) or 10

        if historySize ~= historySize
            or historySize == math.huge
            or historySize < 0 then
          historySize = 10
        end

        historySize = math.floor(historySize)

        cursor[historySize + 1] = nil
      end

      cursor[0] = nil

      -- Сбрасываем состояние курсора.
      cursor:update()

      -- Сохраняем остаток текста для следующего чтения.
      cursor.next = overflow

      return result
    end

    -- Обновляем отображение курсора.
    cursor:echo()

    -- Ожидаем системное событие.
    local pack = table.pack(
      computer.pullSignal(
        tty.window.blink and 0.5 or math.huge
      )
    )

    local name = pack[1]

    -- Обновляем состояние мигания.
    cursor:echo(not name)

    if name then
      local filterAddress = addressCheck[name]

      -- Проверяем, что событие пришло от нужного устройства.
      if not filterAddress
          or filterAddress() == pack[2] then

        local ret, why = cursor:handle(
          name,
          table.unpack(pack, 3, pack.n)
        )

        if not ret then
          return ret, why
        end
      end
    end
  end
end

-- =========================================================
-- ПОДКЛЮЧЕНИЕ РАСШИРЕННОГО КУРСОРА
-- =========================================================

require("package").delay(
  core_cursor,
  "/lib/core/full_cursor.lua"
)

return core_cursor
