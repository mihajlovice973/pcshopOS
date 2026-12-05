
--[[
  pcshopOS
  Системная библиотека управления терминалом.

  Возможности:
  - Создание псевдотерминалов (PTY).
  - Управление отдельными окнами процессов.
  - Чтение пользовательского ввода.
  - Маскировка вводимых символов.
  - Проверка вводимых данных.
  - Управление курсором.
  - Обработка событий.
  - Управление выводом текста.

  Совместимость: OpenComputers / OpenOS
]]

local tty = require("tty")
local computer = require("computer")
local process = require("process")
local event = require("event")
local core_cursor = require("core/cursor")

local kb = require("keyboard")
local keys = kb.keys

local term = setmetatable({
  internal = {}
}, {
  __index = tty
})

local unpack = table.unpack or unpack

-- =========================================================
-- Выполнение функции в контексте окна
-- =========================================================

-- Временно переключает окно текущего процесса.
--
-- После выполнения функции прежнее окно восстанавливается,
-- даже если функция завершилась ошибкой.
--
-- Все возвращаемые значения сохраняются.

local function as_window(window, func, ...)
  local data = process.info().data

  if not data.window or not window then
    return func(...)
  end

  local previous = rawget(data, "window")

  data.window = window

  local results = table.pack(pcall(func, ...))

  -- Всегда восстанавливаем предыдущее окно.
  data.window = previous

  -- Передаем ошибку вызывающему коду.
  if not results[1] then
    error(results[2], 0)
  end

  return unpack(results, 2, results.n)
end

-- =========================================================
-- Создание псевдотерминала
-- =========================================================

function term.internal.open(...)
  local dx, dy, w, h = ...

  local window = {
    fullscreen = select("#", ...) == 0,
    blink = true,
    output_buffer = ""
  }

  -- Совместимость со старым кодом,
  -- который напрямую использует window.w и window.h.
  --
  -- Например, некоторые версии WOCChat.

  setmetatable(window, {
    __index = function(tbl, key)
      if key == "w" then
        key = "width"
      elseif key == "h" then
        key = "height"
      end

      return rawget(tbl, key)
    end,

    __newindex = function(tbl, key, value)
      if key == "w" then
        key = "width"
      elseif key == "h" then
        key = "height"
      end

      return rawset(tbl, key, value)
    end
  })

  -- При первом создании PTY переносим старое
  -- глобальное окно TTY в основной процесс.
  if rawget(tty, "window") then
    for _, p in pairs(process.list) do
      if not p.parent then
        p.data.window = tty.window
        break
      end
    end

    tty.window = nil

    -- Теперь окно определяется контекстом процесса.
    setmetatable(tty, {
      __index = function(_, key)
        if key == "window" then
          return process.info().data.window
        end
      end
    })
  end

  -- Настраиваем область терминала.
  as_window(
    window,
    tty.setViewport,
    w,
    h,
    dx,
    dy,
    1,
    1
  )

  -- Привязываем GPU к новому окну.
  as_window(
    window,
    tty.bind,
    tty.gpu()
  )

  return window
end

-- =========================================================
-- Создание обработчика курсора
-- =========================================================

local function create_cursor(history, ops)
  local cursor = history or {}

  cursor.hint = ops.hint or cursor.hint

  -- -------------------------------------------------------
  -- Проверка вводимых данных
  -- -------------------------------------------------------

  local filter = ops.filter or cursor.filter

  if filter then
    -- Строковый фильтр интерпретируется
    -- как Lua-шаблон поиска.
    if type(filter) == "string" then
      local filter_text = filter

      filter = function(value)
        return value:match(filter_text)
      end
    end

    function cursor:handle(name, char, code)
      if name == "key_down"
        and (code == keys.enter or code == keys.numpadenter) then

        -- Не разрешаем отправлять некорректный ввод.
        if not filter(self.data) then
          computer.beep(2000, 0.1)
          return true
        end
      end

      return self.super.handle(self, name, char, code)
    end
  end

  -- -------------------------------------------------------
  -- Маскировка ввода и запрет переноса строк
  -- -------------------------------------------------------

  local pwchar = ops.pwchar or cursor.pwchar

  local nobreak =
    ops.dobreak == false or cursor.dobreak == false

  if pwchar or nobreak then
    -- Если передан символ маскировки,
    -- превращаем его в функцию.
    if type(pwchar) == "string" then
      local pwchar_text = pwchar

      pwchar = function(value)
        return value:gsub(".", pwchar_text)
      end
    end

    function cursor:echo(arg, ...)
      -- Не маскируем управляющие ANSI-последовательности.
      -- Пустая строка используется для прокрутки.
      if pwchar
        and type(arg) == "string"
        and #arg > 0
        and not arg:match("^\27") then

        arg = pwchar(arg)

      elseif nobreak and arg == "\n" then
        -- Запрещаем переход на новую строку.
        arg = ""
      end

      return self.super.echo(self, arg, ...)
    end
  end

  return core_cursor.new(
    cursor,
    cursor.nowrap and core_cursor.horizontal
  )
end

-- =========================================================
-- Вывод текста
-- =========================================================

-- Не используем term.write = io.write,
-- поскольку io.write обращается к метатаблице.

function term.write(value, wrap)
  io.stdout:flush()

  local previous_nowrap = tty.window.nowrap

  tty.window.nowrap = wrap == false

  -- Защищаем восстановление параметра nowrap.
  local result = table.pack(
    pcall(function()
      io.write(value)
      io.stdout:flush()
    end)
  )

  tty.window.nowrap = previous_nowrap

  if not result[1] then
    error(result[2], 0)
  end
end

-- =========================================================
-- Чтение пользовательского ввода
-- =========================================================

-- history — история ввода.
-- dobreak — разрешить переход на новую строку.
-- hint — подсказка для курсора.
-- pwchar — символ маскировки пароля.
-- filter — функция или Lua-шаблон проверки ввода.

function term.read(history, dobreak, hint, pwchar, filter)
  tty.window.cursor = create_cursor(history, {
    dobreak = dobreak,
    pwchar = pwchar,
    filter = filter,
    hint = hint
  })

  return io.stdin:readLine(false)
end

-- =========================================================
-- Получение размеров рабочей области
-- =========================================================

function term.getGlobalArea()
  local w, h, dx, dy = tty.getViewport()

  return dx + 1, dy + 1, w, h
end

-- =========================================================
-- Очистка текущей строки
-- =========================================================

function term.clearLine()
  term.write("\27[2K\27[999D")
end

-- =========================================================
-- Управление миганием курсора
-- =========================================================

function term.setCursorBlink(enabled)
  tty.window.blink = enabled
end

function term.getCursorBlink()
  return tty.window.blink
end

-- =========================================================
-- Ожидание событий
-- =========================================================

-- Поддерживает:
-- term.pull()
-- term.pull("key_down")
-- term.pull(5)
-- term.pull(5, "key_down")
--
-- Числовой первый аргумент задает тайм-аут в секундах.

function term.pull(...)
  local args = table.pack(...)

  local timeout = math.huge

  if type(args[1]) == "number" then
    timeout = computer.uptime() + table.remove(args, 1)
    args.n = args.n - 1
  end

  local cursor = core_cursor.new()

  while timeout >= computer.uptime() do
    -- Обновляем курсор перед ожиданием события.
    cursor:echo()

    local result = table.pack(
      event.pull(
        0.5,
        unpack(args, 1, args.n)
      )
    )

    -- Обновляем состояние курсора после ожидания.
    cursor:echo(not result[1])

    if result.n > 1 then
      return unpack(result, 1, result.n)
    end
  end
end

-- =========================================================
-- Привязка GPU
-- =========================================================

function term.bind(gpu, window)
  return as_window(
    window,
    tty.bind,
    gpu
  )
end

-- =========================================================
-- Прокрутка терминала
-- =========================================================

term.scroll = tty.stream.scroll

-- Внутренняя функция переключения контекста окна.
term.internal.run_in_window = as_window

return term
