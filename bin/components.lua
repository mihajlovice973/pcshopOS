
-- =========================================================
-- pcshopOS: COMPONENT — УПРАВЛЕНИЕ КОМПОНЕНТАМИ
-- =========================================================
-- Назначение:
--   Просмотр подключённых компонентов OpenComputers.
--
-- Использование:
--   component [ПАРАМЕТРЫ] [ФИЛЬТРЫ...]
--
-- Параметры:
--   -l              Подробная информация о методах.
--   --limit=N       Ограничить количество компонентов.
--   --help          Показать справку.
--   --version       Показать версию.
--
-- =========================================================

local component = require("component")
local shell = require("shell")
local text = require("text")

local VERSION = "1.1.0"

-- =========================================================
-- СПРАВКА
-- =========================================================

local HELP = [[
Использование:
  component [ПАРАМЕТРЫ] [ФИЛЬТРЫ...]

Назначение:
  Показывает подключённые компоненты OpenComputers.

Параметры:
  -l              Подробно показать методы компонентов.
  --limit=N       Ограничить количество компонентов.
  --help          Показать эту справку.
  --version       Показать версию.

Фильтры:
  Можно указать один или несколько типов компонентов.

Примеры:
  component
  component computer
  component filesystem
  component gpu screen
  component -l
  component --limit=5
  component -l filesystem

Информация:
  Название       Тип компонента.
  Адрес          Уникальный адрес компонента.
  Методы         Доступные функции компонента.
  Документация   Описание методов API.

Примечание:
  Команда только отображает информацию.
  Она не изменяет состояние компонентов.
]]

-- =========================================================
-- ОБРАБОТКА ОШИБОК
-- =========================================================

local function writeError(message)
  io.stderr:write("component: ошибка: ", tostring(message), "\n")
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options, reason = shell.parse(...)

if not args or not options then
  writeError(reason or "не удалось разобрать параметры.")
  return 1
end

if options.help then
  io.write(HELP)
  return 0
end

if options.version then
  io.write("component для pcshopOS, версия ", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

local longInfo = options.l
local limitValue = options.limit

for key in pairs(options) do
  if key ~= "l" and key ~= "limit" then
    writeError("неизвестный параметр: " .. tostring(key))
    io.stderr:write("Используйте component --help для справки.\n")
    return 1
  end
end

-- =========================================================
-- ПРОВЕРКА ЛИМИТА
-- =========================================================

local limit = math.huge

if limitValue ~= nil then
  limit = tonumber(limitValue)

  if not limit or limit < 1 or limit ~= math.floor(limit) then
    writeError("параметр --limit должен быть положительным целым числом.")
    return 1
  end
end

-- =========================================================
-- ПОЛУЧЕНИЕ ФИЛЬТРОВ
-- =========================================================

if #args == 0 then
  args[1] = ""
end

-- =========================================================
-- СБОР КОМПОНЕНТОВ
-- =========================================================

local components = {}
local overallError = false

for _, filter in ipairs(args) do
  local success, iterator = pcall(component.list, filter)

  if not success or not iterator then
    writeError("не удалось получить список компонентов: " .. tostring(filter))
    overallError = true
  else
    while true do
      local result, address, name = pcall(iterator)

      if not result then
        writeError("ошибка чтения списка компонентов: " .. tostring(address))
        overallError = true
        break
      end

      if address == nil then
        break
      end

      if type(address) == "string" and type(name) == "string" then
        components[address] = name
      end
    end
  end
end

-- =========================================================
-- СОРТИРОВКА КОМПОНЕНТОВ
-- =========================================================

local sorted = {}

for address, name in pairs(components) do
  sorted[#sorted + 1] = {
    address = address,
    name = name
  }
end

table.sort(sorted, function(a, b)
  if a.name == b.name then
    return a.address < b.address
  end

  return a.name < b.name
end)

-- =========================================================
-- ФОРМАТИРОВАНИЕ ВЫВОДА
-- =========================================================

local padTo = 1

local function stringLength(value)
  return #value
end

for _, item in ipairs(sorted) do
  local length = stringLength(item.name)

  if length > padTo then
    padTo = length
  end
end

padTo = padTo + 2
padTo = padTo + (8 - padTo % 8)

-- =========================================================
-- ПОЛУЧЕНИЕ ДОКУМЕНТАЦИИ МЕТОДОВ
-- =========================================================

local function showMethods(address)
  local success, proxy = pcall(component.proxy, address)

  if not success or type(proxy) ~= "table" then
    writeError("не удалось получить методы компонента: " .. address)
    overallError = true
    return
  end

  local methods = {}
  local methodWidth = 1

  for name, member in pairs(proxy) do
    if type(name) == "string"
      and (type(member) == "function" or type(member) == "table") then

      methods[#methods + 1] = name

      if #name > methodWidth then
        methodWidth = #name
      end
    end
  end

  table.sort(methods)

  methodWidth = methodWidth + 2
  methodWidth = methodWidth + (8 - methodWidth % 8)

  if #methods == 0 then
    io.write("  Методы отсутствуют.\n")
    return
  end

  for _, name in ipairs(methods) do
    local doc

    local docSuccess, documentation = pcall(
      component.doc,
      address,
      name
    )

    if docSuccess and documentation ~= nil then
      doc = tostring(documentation)
    else
      local valueSuccess, value = pcall(function()
        return proxy[name]
      end)

      doc = valueSuccess and tostring(value) or "Описание недоступно"
    end

    io.write(
      "  ",
      text.padRight(name, methodWidth),
      doc,
      "\n"
    )
  end
end

-- =========================================================
-- ВЫВОД КОМПОНЕНТОВ
-- =========================================================

local displayed = 0

for _, item in ipairs(sorted) do
  if displayed >= limit then
    break
  end

  io.write(
    text.padRight(item.name, padTo),
    item.address,
    "\n"
  )

  displayed = displayed + 1

  if longInfo then
    showMethods(item.address)
    io.write("\n")
  end
end

-- =========================================================
-- ИТОГОВАЯ ИНФОРМАЦИЯ
-- =========================================================

if displayed == 0 then
  io.write("Подходящие компоненты не найдены.\n")
else
  io.write(
    "Всего показано компонентов: ",
    tostring(displayed),
    "\n"
  )
end

if overallError then
  return 1
end

return 0
