
-- =========================================================
-- pcshopOS: TIME — ИЗМЕРЕНИЕ ВРЕМЕНИ ВЫПОЛНЕНИЯ
-- =========================================================
-- Назначение:
--   Измерение времени выполнения системной команды.
--
-- Использование:
--   time КОМАНДА [АРГУМЕНТЫ...]
--
-- Параметры:
--   -h, --help     Показать справку.
--   -V, --version  Показать версию.
--
-- Отображает:
--   real — реальное прошедшее время.
--   cpu  — процессорное время.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local computer = require("computer")
local sh = require("sh")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = require("shell").parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.h or options.help then
  io.write([[
Использование: time КОМАНДА [АРГУМЕНТЫ...]

Назначение:
  Запускает команду и измеряет время её выполнения.

Параметры:
  -h, --help     Показать справку.
  -V, --version  Показать версию.

Показатели:
  real  Реальное прошедшее время.
  cpu   Процессорное время.

Примеры:
  time ls
  time tree /
  time cat /etc/hostname
  time myprogram argument

Примечание:
  Код завершения запускаемой команды сохраняется.
]])
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("time — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if #args == 0 then
  io.stderr:write(
    "time: необходимо указать команду для выполнения\n"
  )

  io.write("Использование: time КОМАНДА [АРГУМЕНТЫ...]\n")

  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ НАЧАЛЬНЫХ ПОКАЗАТЕЛЕЙ
-- =========================================================

local realBeforeSuccess, realBefore = pcall(
  computer.uptime
)

if not realBeforeSuccess
  or type(realBefore) ~= "number"
  or realBefore ~= realBefore
  or realBefore == math.huge then

  io.stderr:write(
    "time: не удалось получить системное время\n"
  )

  return 1
end

local cpuBeforeSuccess, cpuBefore = pcall(os.clock)

if not cpuBeforeSuccess
  or type(cpuBefore) ~= "number"
  or cpuBefore ~= cpuBefore
  or cpuBefore == math.huge then

  io.stderr:write(
    "time: не удалось получить процессорное время\n"
  )

  return 1
end

-- =========================================================
-- ВЫПОЛНЕНИЕ КОМАНДЫ
-- =========================================================

local commandSuccess, commandError = pcall(
  sh.execute,
  nil,
  table.unpack(args)
)

local cmdResult = 1

if commandSuccess then

  -- Получаем код завершения команды.
  local exitSuccess, exitCode = pcall(
    sh.getLastExitCode
  )

  if exitSuccess and type(exitCode) == "number" then
    cmdResult = exitCode
  else
    io.stderr:write(
      "time: не удалось получить код завершения команды\n"
    )
  end

else

  io.stderr:write(
    "time: ошибка выполнения команды: ",
    tostring(commandError),
    "\n"
  )

end

-- =========================================================
-- ПОЛУЧЕНИЕ КОНЕЧНЫХ ПОКАЗАТЕЛЕЙ
-- =========================================================

local realAfterSuccess, realAfter = pcall(
  computer.uptime
)

local cpuAfterSuccess, cpuAfter = pcall(os.clock)

-- =========================================================
-- РАСЧЁТ ВРЕМЕНИ
-- =========================================================

local realDiff = 0
local cpuDiff = 0

if realAfterSuccess
  and type(realAfter) == "number"
  and realAfter == realAfter
  and realAfter ~= math.huge
  and realAfter >= realBefore then

  realDiff = realAfter - realBefore
else
  io.stderr:write(
    "time: ошибка получения конечного системного времени\n"
  )
end

if cpuAfterSuccess
  and type(cpuAfter) == "number"
  and cpuAfter == cpuAfter
  and cpuAfter ~= math.huge
  and cpuAfter >= cpuBefore then

  cpuDiff = cpuAfter - cpuBefore
else
  io.stderr:write(
    "time: ошибка получения конечного процессорного времени\n"
  )
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ ВРЕМЕНИ
-- =========================================================

local function formatDuration(seconds)
  local minutes = math.floor(seconds / 60)
  local remainingSeconds = seconds % 60

  return string.format(
    "%5dm%.3fs",
    minutes,
    remainingSeconds
  )
end

-- =========================================================
-- ВЫВОД РЕЗУЛЬТАТОВ
-- =========================================================

io.write(
  "Реальное время:       ",
  formatDuration(realDiff),
  "\n"
)

io.write(
  "Процессорное время:   ",
  formatDuration(cpuDiff),
  "\n"
)

io.write(
  "Код завершения:       ",
  tostring(cmdResult),
  "\n"
)

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

return cmdResult

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
