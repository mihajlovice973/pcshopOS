
-- =========================================================
-- pcshopOS: RESOLUTION — УПРАВЛЕНИЕ РАЗРЕШЕНИЕМ ЭКРАНА
-- =========================================================
-- Назначение:
--   Просмотр и изменение разрешения экрана.
--
-- Использование:
--   resolution
--   resolution ШИРИНА ВЫСОТА
--
-- Примеры:
--   resolution
--   resolution 80 25
--   resolution 160 50
--
-- Совместимость:
--   OpenComputers / OpenOS API / pcshopOS.
-- =========================================================

local shell = require("shell")
local tty = require("tty")

-- =========================================================
-- ПАРАМЕТРЫ
-- =========================================================

local VERSION = "1.1.0"

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

local function showHelp()
  io.write([[
pcshopOS — управление разрешением экрана

Использование:
  resolution
  resolution ШИРИНА ВЫСОТА

Команды:
  resolution
      Показать текущее разрешение экрана.

  resolution ШИРИНА ВЫСОТА
      Установить новое разрешение экрана.

Параметры:
  -h, --help
      Показать эту справку.

  -V, --version
      Показать версию.

Примеры:
  resolution
  resolution 80 25
  resolution 160 50

Примечание:
  Доступное разрешение зависит от графического
  адаптера и подключённого экрана.
]])
end

if options.help or options.h then
  showHelp()
  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.version or options.V then
  io.write("resolution — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА НЕИЗВЕСТНЫХ ПАРАМЕТРОВ
-- =========================================================

for option in pairs(options) do
  io.stderr:write(
    "resolution: неизвестный параметр: -",
    tostring(option),
    "\n"
  )
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ GPU
-- =========================================================

local success, gpu = pcall(tty.gpu)

if not success or not gpu then
  io.stderr:write(
    "resolution: графический адаптер недоступен\n"
  )

  return 1
end

-- =========================================================
-- ПРОСМОТР ТЕКУЩЕГО РАЗРЕШЕНИЯ
-- =========================================================

if #args == 0 then

  local result, w, h = pcall(
    gpu.getViewport
  )

  if not result or not w or not h then
    io.stderr:write(
      "resolution: не удалось получить разрешение экрана\n"
    )

    return 1
  end

  io.write(
    tostring(w),
    " ",
    tostring(h),
    "\n"
  )

  return 0
end

-- =========================================================
-- ПРОВЕРКА КОЛИЧЕСТВА АРГУМЕНТОВ
-- =========================================================

if #args ~= 2 then

  io.stderr:write(
    "resolution: необходимо указать ширину и высоту\n"
  )

  io.stderr:write(
    "Используйте 'resolution --help' для справки.\n"
  )

  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ РАЗМЕРОВ
-- =========================================================

local width = tonumber(args[1])
local height = tonumber(args[2])

if not width or not height then
  io.stderr:write(
    "resolution: ширина и высота должны быть числами\n"
  )

  return 1
end

-- Проверяем целочисленные значения.
if width ~= math.floor(width)
  or height ~= math.floor(height) then

  io.stderr:write(
    "resolution: ширина и высота должны быть целыми числами\n"
  )

  return 1
end

-- Проверяем положительные значения.
if width < 1 or height < 1 then
  io.stderr:write(
    "resolution: ширина и высота должны быть больше нуля\n"
  )

  return 1
end

-- =========================================================
-- ИЗМЕНЕНИЕ РАЗРЕШЕНИЯ
-- =========================================================

local result, reason = gpu.setResolution(
  width,
  height
)

if not result then

  if reason then
    io.stderr:write(
      "resolution: не удалось изменить разрешение: ",
      tostring(reason),
      "\n"
    )
  else
    io.stderr:write(
      "resolution: запрошенное разрешение не установлено\n"
    )
  end

  return 1
end

-- =========================================================
-- ОБНОВЛЕНИЕ ТЕРМИНАЛА
-- =========================================================

local clearSuccess, clearError = pcall(
  tty.clear
)

if not clearSuccess then
  io.stderr:write(
    "resolution: разрешение изменено, но очистить терминал не удалось: ",
    tostring(clearError),
    "\n"
  )

  return 1
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
