
-- =========================================================
-- pcshopOS: HOSTNAME — ИМЯ КОМПЬЮТЕРА
-- =========================================================
-- Назначение:
--   Просмотр и изменение имени компьютера.
--
-- Файл настроек:
--   /etc/hostname
--
-- Использование:
--   hostname
--   hostname <новое_имя>
--   hostname --update
--
-- Возможности:
--   Просмотр текущего имени.
--   Изменение имени компьютера.
--   Обновление переменных окружения.
--
-- =========================================================

local shell = require("shell")

local CONFIG_FILE = "/etc/hostname"
local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "hostname: ошибка: ",
    tostring(message),
    "\n"
  )
end

local function showHelp()
  io.write([[
Использование:
  hostname [параметры] [имя]

Назначение:
  Просмотр и изменение имени компьютера.

Параметры:
  -h, --help      Показать справку.
  --update        Обновить переменные окружения.

Аргументы:
  имя             Новое имя компьютера.

Примеры:
  hostname
  hostname pcshop
  hostname --update

Файл настроек:
  /etc/hostname

Переменные окружения:
  HOSTNAME
  HOSTNAME_SEPARATOR
]])
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.help or options.h then
  showHelp()
  return 0
end

if options.version then
  io.write("hostname для pcshopOS, версия ", VERSION, "\n")
  return 0
end

for name in pairs(options) do
  if name ~= "update" then
    writeError("неизвестный параметр: --" .. tostring(name))
    return 1
  end
end

if #args > 1 then
  writeError("укажите только одно имя компьютера.")
  io.write("Использование: hostname [имя]\n")
  return 1
end

-- =========================================================
-- ЧТЕНИЕ ИМЕНИ КОМПЬЮТЕРА
-- =========================================================

local function readHostname()
  local file, reason = io.open(CONFIG_FILE, "r")

  if not file then
    return nil, reason
  end

  local success, hostname = pcall(
    file.read,
    file,
    "*l"
  )

  local closeSuccess, closeError = pcall(
    file.close,
    file
  )

  if not success then
    return nil, hostname
  end

  if not closeSuccess then
    return nil, closeError
  end

  if hostname == nil then
    return nil, "файл имени компьютера пуст."
  end

  hostname = hostname:match("^%s*(.-)%s*$")

  if hostname == "" then
    return nil, "имя компьютера не задано."
  end

  return hostname
end

-- =========================================================
-- ЗАПИСЬ ИМЕНИ КОМПЬЮТЕРА
-- =========================================================

local function writeHostname(hostname)
  local file, reason = io.open(CONFIG_FILE, "w")

  if not file then
    return false, reason
  end

  local success, writeErrorMessage = pcall(
    file.write,
    file,
    hostname,
    "\n"
  )

  if not success then
    pcall(file.close, file)
    return false, writeErrorMessage
  end

  local closeSuccess, closeError = pcall(
    file.close,
    file
  )

  if not closeSuccess then
    return false, closeError
  end

  return true
end

-- =========================================================
-- ОБНОВЛЕНИЕ ПЕРЕМЕННЫХ ОКРУЖЕНИЯ
-- =========================================================

local function updateEnvironment(hostname)
  local separator = ""

  if hostname and #hostname > 0 then
    separator = ":"
  end

  local success, reason = pcall(
    os.setenv,
    "HOSTNAME_SEPARATOR",
    separator
  )

  if not success then
    return false, reason
  end

  success, reason = pcall(
    os.setenv,
    "HOSTNAME",
    hostname
  )

  if not success then
    return false, reason
  end

  return true
end

-- =========================================================
-- ОСНОВНАЯ ЛОГИКА
-- =========================================================

local hostname = args[1]

-- Изменение имени компьютера.
if hostname then
  if hostname:find("[%c]") then
    writeError("имя компьютера не должно содержать управляющие символы.")
    return 1
  end

  local success, reason = writeHostname(hostname)

  if not success then
    writeError(
      "не удалось сохранить имя компьютера: " ..
      tostring(reason)
    )
    return 1
  end

  -- После записи обновляем переменные окружения.
  options.update = true
end

-- Если имя не указано, читаем его из конфигурации.
if not hostname then
  local reason

  hostname, reason = readHostname()

  if not hostname and not options.update then
    writeError(
      "имя компьютера не задано: " ..
      tostring(reason or "файл конфигурации недоступен")
    )
    return 1
  end
end

-- =========================================================
-- ОБНОВЛЕНИЕ ОКРУЖЕНИЯ ИЛИ ВЫВОД ИМЕНИ
-- =========================================================

if options.update then
  local success, reason = updateEnvironment(hostname)

  if not success then
    writeError(
      "не удалось обновить переменные окружения: " ..
      tostring(reason)
    )
    return 1
  end

  return 0
end

if hostname then
  io.write(hostname, "\n")
  return 0
end

writeError("имя компьютера не задано.")
return 1
