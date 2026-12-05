
-- =========================================================
-- pcshopOS: LSHW — ИНФОРМАЦИЯ ОБ ОБОРУДОВАНИИ
-- =========================================================
-- Назначение:
--   Отображение информации об аппаратных компонентах.
--
-- Использование:
--   lshw [ПАРАМЕТРЫ]
--
-- Параметры:
--   -t    Показать класс устройства.
--   -d    Показать описание.
--   -p    Показать название продукта.
--   -v    Показать производителя.
--   -c    Показать ёмкость.
--   -w    Показать ширину.
--   -s    Показать тактовую частоту.
--
--   -a    Показать все характеристики.
--   -q    Краткий вывод.
--   -h    Показать справку.
--   --help
--   --version
--
-- =========================================================

local computer = require("computer")
local shell = require("shell")
local text = require("text")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("lshw: ошибка: ", tostring(message), "\n")
end

local function showHelp()
  io.write([[
Использование:
  lshw [ПАРАМЕТРЫ]

Назначение:
  Отображает информацию об аппаратных компонентах компьютера.

Параметры:
  -t          Показать класс устройства.
  -d          Показать описание устройства.
  -p          Показать название продукта.
  -v          Показать производителя.
  -c          Показать ёмкость.
  -w          Показать ширину.
  -s          Показать тактовую частоту.
  -a          Показать все характеристики.
  -q          Краткий вывод.
  -h, --help  Показать справку.
  --version   Показать версию.

Примеры:
  lshw
  lshw -a
  lshw -t -d -p
  lshw -v -c
  lshw -q
]])
end

local function safeString(value)
  if value == nil then
    return "-"
  end

  return tostring(value)
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

if options.h or options.help then
  showHelp()
  return 0
end

if options.version then
  io.write("lshw для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if #args > 0 then
  writeError("команда не принимает позиционные аргументы.")
  return 1
end

local allowedOptions = {
  t = true,
  d = true,
  p = true,
  v = true,
  c = true,
  w = true,
  s = true,
  a = true,
  q = true,
}

for name in pairs(options) do
  if not allowedOptions[name] then
    writeError("неизвестный параметр: -" .. tostring(name))
    return 1
  end
end

-- =========================================================
-- ВЫБОР СТОЛБЦОВ
-- =========================================================

local columns = {}

local all = options.a

-- Если параметры не указаны, используем стандартный режим.
if not next(options) then
  options.t = true
  options.d = true
  options.p = true
end

local definitions = {
  {option = "t", name = "Class", label = "Класс"},
  {option = "d", name = "Description", label = "Описание"},
  {option = "p", name = "Product", label = "Продукт"},
  {option = "v", name = "Vendor", label = "Производитель"},
  {option = "c", name = "Capacity", label = "Ёмкость"},
  {option = "w", name = "Width", label = "Ширина"},
  {option = "s", name = "Clock", label = "Частота"},
}

for _, definition in ipairs(definitions) do
  if all or options[definition.option] then
    columns[#columns + 1] = {
      key = definition.name:lower(),
      label = definition.label,
    }
  end
end

-- =========================================================
-- ПОЛУЧЕНИЕ ИНФОРМАЦИИ ОБ УСТРОЙСТВАХ
-- =========================================================

local success, devices = pcall(computer.getDeviceInfo)

if not success or type(devices) ~= "table" then
  writeError("не удалось получить информацию об устройствах.")
  return 1
end

local entries = {}

for address, info in pairs(devices) do
  if type(info) == "table" then
    entries[#entries + 1] = {
      address = tostring(address),
      info = info,
    }
  end
end

-- Сортировка по адресу.
table.sort(entries, function(a, b)
  return a.address < b.address
end)

if #entries == 0 then
  io.write("Подключённые устройства не обнаружены.\n")
  return 0
end

-- =========================================================
-- РАСЧЁТ ШИРИНЫ СТОЛБЦОВ
-- =========================================================

local widths = {}

for i, column in ipairs(columns) do
  widths[i] = #column.label

  for _, entry in ipairs(entries) do
    local value = safeString(entry.info[column.key])

    if #value > widths[i] then
      widths[i] = #value
    end
  end
end

-- =========================================================
-- ФОРМИРОВАНИЕ ТАБЛИЦЫ
-- =========================================================

local function printCell(value, width)
  value = safeString(value)

  io.write(text.padRight(value, width + 2))
end

local function printSeparator()
  io.write(string.rep("-", 12))

  for _, width in ipairs(widths) do
    io.write(string.rep("-", width + 2))
  end

  io.write("\n")
end

-- Заголовок.
io.write(text.padRight("АДРЕС", 12))

for i, column in ipairs(columns) do
  printCell(column.label, widths[i])
end

io.write("\n")
printSeparator()

-- =========================================================
-- ВЫВОД УСТРОЙСТВ
-- =========================================================

for _, entry in ipairs(entries) do
  local address = entry.address

  local shortAddress

  if #address > 8 then
    shortAddress = address:sub(1, 8) .. "..."
  else
    shortAddress = address
  end

  io.write(text.padRight(shortAddress, 12))

  for i, column in ipairs(columns) do
    printCell(
      entry.info[column.key],
      widths[i]
    )
  end

  io.write("\n")
end

-- =========================================================
-- ИТОГОВАЯ ИНФОРМАЦИЯ
-- =========================================================

if not options.q then
  io.write("\n")
  io.write("Всего устройств: ", tostring(#entries), "\n")
end

return 0
