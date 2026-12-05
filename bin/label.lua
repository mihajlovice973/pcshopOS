
-- =========================================================
-- pcshopOS: LABEL — УПРАВЛЕНИЕ МЕТКАМИ УСТРОЙСТВ
-- =========================================================
-- Назначение:
--   Просмотр и изменение меток устройств OpenComputers.
--
-- Использование:
--   label [-a] <устройство> [метка]
--
-- Возможности:
--   Просмотр метки устройства.
--   Изменение метки устройства.
--   Поиск устройства по адресу или метке.
--   Поиск устройства по пути DevFS.
--
-- =========================================================

local shell = require("shell")
local devfs = require("devfs")
local component = require("component")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "label: ошибка: ",
    tostring(message),
    "\n"
  )
end

local function showHelp()
  io.write([[
Использование:
  label [параметры] <устройство> [метка]

Назначение:
  Просмотр и изменение меток устройств.

Параметры:
  -a              Искать устройство по адресу или метке.
  -h, --help      Показать справку.
  --version       Показать версию.

Аргументы:
  устройство      Путь, адрес или метка устройства.
  метка           Новая метка устройства.

Примеры:
  label /dev/hdd
  label /dev/hdd Данные
  label -a 01234567
  label -a Данные

Если метка не указана:
  Команда выводит текущую метку устройства.

Если метка отсутствует:
  Выводится сообщение об ошибке.

Примечание:
  Метки устройств используются файловой системой DevFS.
]])
end

local function safeCall(callback, ...)
  local result = {pcall(callback, ...)}
  
  if not result[1] then
    return false, result[2]
  end

  return true, result[2], result[3]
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
  io.write("label для pcshopOS, версия ", VERSION, "\n")
  return 0
end

for name in pairs(options) do
  if name ~= "a" then
    writeError("неизвестный параметр: --" .. tostring(name))
    return 1
  end
end

if #args < 1 then
  writeError("не указано устройство.")
  io.write("Использование: label [-a] <устройство> [метка]\n")
  return 1
end

if #args > 2 then
  writeError("слишком много аргументов.")
  io.write("Использование: label [-a] <устройство> [метка]\n")
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ АРГУМЕНТОВ
-- =========================================================

local filter = args[1]
local newLabel = args[2]

if type(filter) ~= "string" or filter == "" then
  writeError("некорректное имя устройства.")
  return 1
end

-- =========================================================
-- ПОИСК УСТРОЙСТВА
-- =========================================================

local proxy
local reason

if options.a then
  local listSuccess, iterator = safeCall(component.list)

  if not listSuccess then
    writeError(iterator)
    return 1
  end

  if type(iterator) ~= "function" then
    writeError("не удалось получить список устройств.")
    return 1
  end

  local prefixLength = #filter

  for address, componentType in iterator do
    -- Сначала проверяем совпадение адреса.
    if address:sub(1, prefixLength) == filter then
      local proxySuccess, result, proxyError =
        safeCall(component.proxy, address)

      if proxySuccess and result then
        proxy = result
        break
      end

      reason = proxyError
    end

    -- Если адрес не совпал, проверяем метку.
    if not proxy then
      local proxySuccess, temporaryProxy =
        safeCall(component.proxy, address)

      if proxySuccess and temporaryProxy then
        local labelSuccess, currentLabel =
          safeCall(devfs.getDeviceLabel, temporaryProxy)

        if labelSuccess and currentLabel == filter then
          proxy = temporaryProxy
          break
        end
      end
    end
  end

  if not proxy and not reason then
    reason = "устройство с таким адресом или меткой не найдено."
  end
else
  local deviceSuccess, result, deviceError =
    safeCall(devfs.getDevice, filter)

  if not deviceSuccess then
    reason = result
  else
    proxy = result
    reason = deviceError
  end
end

if not proxy then
  writeError(reason or "устройство не найдено.")
  return 1
end

-- =========================================================
-- ПРОСМОТР ТЕКУЩЕЙ МЕТКИ
-- =========================================================

if newLabel == nil then
  local success, currentLabel =
    safeCall(devfs.getDeviceLabel, proxy)

  if not success then
    writeError(currentLabel)
    return 1
  end

  if currentLabel == nil or currentLabel == "" then
    writeError("у устройства отсутствует метка.")
    return 1
  end

  io.write(tostring(currentLabel), "\n")
  return 0
end

-- =========================================================
-- ИЗМЕНЕНИЕ МЕТКИ
-- =========================================================

local setSuccess, result, setError =
  safeCall(devfs.setDeviceLabel, proxy, newLabel)

if not setSuccess then
  writeError(result)
  return 1
end

if result == false then
  writeError(setError or "не удалось изменить метку устройства.")
  return 1
end

io.write(
  "Метка устройства успешно изменена: ",
  newLabel,
  "\n"
)

return 0
