
-- =========================================================
-- pcshopOS: BOOT — СТАНДАРТНЫЕ ПОТОКИ ВВОДА И ВЫВОДА
-- =========================================================
-- Назначение:
--   Инициализация стандартных потоков системы.
--
-- stdin  — стандартный ввод.
-- stdout — стандартный вывод.
-- stderr — системные ошибки.
--
-- Особенности:
--   - Работа через текстовый терминал.
--   - Красный цвет системных ошибок.
--   - Отключённая буферизация вывода.
--   - Совместимость с буферизованными потоками.
--   - Безопасное закрытие стандартных потоков.
-- =========================================================

local buffer = require("buffer")
local tty_stream = require("tty").stream

-- =========================================================
-- ПРОВЕРКА ТЕРМИНАЛЬНОГО ПОТОКА
-- =========================================================

if type(tty_stream) ~= "table" then
  error("pcshopOS: терминальный поток недоступен")
end

-- =========================================================
-- АДАПТЕР СТАНДАРТНОГО ВВОДА
-- =========================================================

local input_stream = {
  read = function(self, ...)
    if type(tty_stream.read) ~= "function" then
      return nil, "Ввод недоступен"
    end

    return tty_stream:read(...)
  end,

  close = function()
    -- Стандартный терминал закрывать нельзя.
    return true
  end
}

setmetatable(input_stream, {
  __index = tty_stream
})

-- =========================================================
-- АДАПТЕР СТАНДАРТНОГО ВЫВОДА
-- =========================================================

local output_stream = {
  write = function(self, ...)
    if type(tty_stream.write) ~= "function" then
      return nil, "Вывод недоступен"
    end

    return tty_stream:write(...)
  end,

  close = function()
    -- Не закрываем общий терминальный поток.
    return true
  end
}

setmetatable(output_stream, {
  __index = tty_stream
})

-- =========================================================
-- АДАПТЕР СИСТЕМНЫХ ОШИБОК
-- =========================================================

local error_stream = {
  write = function(self, str)
    if type(str) ~= "string" then
      str = tostring(str)
    end

    if type(tty_stream.write) ~= "function" then
      return nil, "Вывод ошибок недоступен"
    end

    return tty_stream:write(
      "\27[31m" .. str .. "\27[37m"
    )
  end,

  close = function()
    -- stderr не должен закрывать терминал.
    return true
  end
}

setmetatable(error_stream, {
  __index = tty_stream
})

-- =========================================================
-- СОЗДАНИЕ БУФЕРИЗОВАННЫХ ПОТОКОВ
-- =========================================================

local core_stdin = buffer.new(
  "r",
  input_stream
)

local core_stdout = buffer.new(
  "w",
  output_stream
)

local core_stderr = buffer.new(
  "w",
  error_stream
)

-- =========================================================
-- НАСТРОЙКА БУФЕРИЗАЦИИ
-- =========================================================

core_stdout:setvbuf("no")
core_stderr:setvbuf("no")

-- =========================================================
-- ОБОЗНАЧЕНИЕ ТЕРМИНАЛЬНЫХ ПОТОКОВ
-- =========================================================

core_stdin.tty = true
core_stdout.tty = true
core_stderr.tty = true

-- =========================================================
-- ДОСТУП К СТАНДАРТНЫМ ПОТОКАМ
-- =========================================================

local io_mt = getmetatable(io) or {}

local previous_index = io_mt.__index

io_mt.__index = function(target, key)
  if key == "stdin" then
    return io.input()
  elseif key == "stdout" then
    return io.output()
  elseif key == "stderr" then
    return io.error()
  end

  if type(previous_index) == "function" then
    return previous_index(target, key)
  elseif type(previous_index) == "table" then
    return previous_index[key]
  end

  return nil
end

setmetatable(io, io_mt)

-- =========================================================
-- НАЗНАЧЕНИЕ СТАНДАРТНЫХ ПОТОКОВ
-- =========================================================

io.input(core_stdin)
io.output(core_stdout)
io.error(core_stderr)

-- =========================================================
-- ЗАВЕРШЕНИЕ ИНИЦИАЛИЗАЦИИ
-- =========================================================

-- Стандартные потоки pcshopOS готовы.
