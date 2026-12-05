
--[[
  pcshopOS
  Модуль генерации UUID.

  Назначение:
  - Создание уникальных идентификаторов.
  - Проверка корректности UUID.
  - Поддержка UUID версии 4.

  Формат:
  xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx

  Совместимость: OpenComputers / Lua 5.2
]]

local uuid = {}

local random = math.random
local format = string.format
local concat = table.concat
local type = type

-- Количество случайных байтов.
local UUID_BYTES = 16

-- Генерация нового UUID версии 4.
function uuid.next()
  local bytes = {}

  -- Генерируем 16 случайных байтов.
  for i = 1, UUID_BYTES do
    bytes[i] = random(0, 255)
  end

  -- Устанавливаем версию UUID: 4.
  -- Старшие 4 бита седьмого байта = 0100.
  bytes[7] = (bytes[7] % 16) + 64

  -- Устанавливаем вариант UUID: RFC 4122.
  -- Старшие 2 бита девятого байта = 10.
  bytes[9] = (bytes[9] % 64) + 128

  -- Формируем UUID.
  return format(
    "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
    unpack(bytes)
  )
end

-- Проверка формата UUID.
function uuid.isValid(value)
  if type(value) ~= "string" then
    return false
  end

  if #value ~= 36 then
    return false
  end

  -- Проверяем формат, версию и вариант.
  local version, variant = value:match(
    "^%x%x%x%x%x%x%x%x%-%x%x%x%x%-([%x])%x%x%x%-([%x])%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$"
  )

  if not version or not variant then
    return false
  end

  return version:lower() == "4"
    and variant:lower():match("^[89ab]$") ~= nil
end

-- Возвращаем версию UUID.
function uuid.version(value)
  if not uuid.isValid(value) then
    return nil
  end

  return 4
end

return uuid
