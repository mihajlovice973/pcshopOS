
-- =========================================================
-- pcshopOS: FLASH — УПРАВЛЕНИЕ ПРОШИВКОЙ EEPROM
-- =========================================================
-- Назначение:
--   Чтение, сохранение и запись прошивки EEPROM.
--
-- Использование:
--   flash [ПАРАМЕТРЫ] [файл.lua] [метка]
--
-- Параметры:
--   -q, --quiet       Тихий режим без вопросов.
--   -l, --list        Показать установленную прошивку.
--   -r, --read        Сохранить установленную прошивку в файл.
--   -h, --help        Показать справку.
--   --version         Показать версию.
--
-- Внимание:
--   Запись EEPROM изменяет загрузочную прошивку.
--   Не выключайте компьютер во время записи.
--
-- =========================================================

local component = require("component")
local shell = require("shell")
local fs = require("filesystem")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "flash: ошибка: ",
    tostring(message),
    "\n"
  )
end

local function showHelp()
  io.write([[
Использование:
  flash [ПАРАМЕТРЫ] [файл.lua] [метка]

Назначение:
  Управление прошивкой установленной EEPROM.

Параметры:
  -q, --quiet       Тихий режим без вопросов.
  -l, --list        Показать текущую прошивку.
  -r, --read        Сохранить прошивку в файл.
  -h, --help        Показать справку.
  --version         Показать версию.

Примеры:
  flash -l
  flash -r backup.lua
  flash bios.lua
  flash -q bios.lua
  flash bios.lua pcshopOS BIOS

Внимание:
  Неправильная прошивка может сделать компьютер
  незагружаемым. Перед записью создайте резервную копию.
]])
end

local function confirm(message)
  io.write(message, "\n")
  io.write("Введите 'д' для подтверждения: ")

  local response = io.read()

  return response
    and response:lower():match("^%s*д") ~= nil
end

local function safeCall(callback, ...)
  local success, result, reason = pcall(callback, ...)

  if not success then
    return false, result
  end

  if result == nil or result == false then
    return false, reason or "операция не выполнена"
  end

  return true, result
end

local function getEEPROM()
  if not component.isAvailable("eeprom") then
    return nil, "EEPROM не обнаружена."
  end

  local success, eeprom = pcall(function()
    return component.eeprom
  end)

  if not success or not eeprom then
    return nil, "Не удалось получить доступ к EEPROM."
  end

  return eeprom
end

-- =========================================================
-- ОБРАБОТКА АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

local function pop(...)
  local result

  for i = 1, select("#", ...) do
    local key = select(i, ...)

    if options[key] ~= nil then
      result = options[key]
      options[key] = nil
    end
  end

  return result
end

local quiet = pop("q", "quiet")
local list = pop("l", "list")
local read = pop("r", "read")
local help = pop("h", "help")
local version = pop("version")

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if help then
  showHelp()
  return 0
end

if version then
  io.write("flash для pcshopOS, версия ", VERSION, "\n")
  return 0
end

if next(options) then
  writeError(
    "неизвестный параметр: " .. tostring(next(options))
  )

  io.write("Используйте flash --help для просмотра справки.\n")
  return 1
end

if (list and read) then
  writeError("нельзя одновременно использовать --list и --read.")
  return 1
end

if list then
  if #args > 0 then
    writeError("параметр --list не принимает имена файлов.")
    return 1
  end
elseif #args < 1 then
  showHelp()
  return 1
end

if #args > 2 then
  writeError("слишком много аргументов.")
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ EEPROM
-- =========================================================

local eeprom, eepromError = getEEPROM()

if not eeprom then
  writeError(eepromError)
  return 1
end

-- =========================================================
-- ПОЛУЧЕНИЕ ИНФОРМАЦИИ О EEPROM
-- =========================================================

local function getEEPROMInfo()
  local success, address = pcall(function()
    return eeprom.address
  end)

  if not success or not address then
    address = "неизвестно"
  end

  local labelSuccess, label = pcall(
    eeprom.getLabel
  )

  if not labelSuccess or not label then
    label = "без метки"
  end

  return address, label
end

-- =========================================================
-- ПРОСМОТР УСТАНОВЛЕННОЙ ПРОШИВКИ
-- =========================================================

local function printROM()
  local success, bios = safeCall(eeprom.get)

  if not success then
    return false, "Не удалось прочитать прошивку: " .. tostring(bios)
  end

  io.write(bios)

  return true
end

-- =========================================================
-- СОХРАНЕНИЕ ПРОШИВКИ В ФАЙЛ
-- =========================================================

local function readROM()
  local fileName = shell.resolve(args[1])

  if not fileName then
    return false, "Не удалось определить путь к файлу."
  end

  if fs.isDirectory(fileName) then
    return false, "Указанный путь является каталогом."
  end

  local exists = fs.exists(fileName)

  if exists and not quiet then
    if not confirm(
      "Файл уже существует: " .. fileName ..
      "\nВы действительно хотите его перезаписать?"
    ) then
      io.write("Операция отменена.\n")
      return true
    end
  end

  local address, label = getEEPROMInfo()

  if not quiet then
    io.write("Чтение EEPROM ", address, "...\n")
  end

  local success, bios = safeCall(eeprom.get)

  if not success then
    return false, "Не удалось прочитать EEPROM: " .. tostring(bios)
  end

  if type(bios) ~= "string" then
    return false, "EEPROM вернула некорректные данные."
  end

  local file, reason = io.open(fileName, "wb")

  if not file then
    return false,
      "Не удалось создать файл: " .. tostring(reason)
  end

  local writeSuccess, writeErrorMessage = pcall(
    file.write,
    file,
    bios
  )

  local closeSuccess, closeError = pcall(
    file.close,
    file
  )

  if not writeSuccess then
    return false,
      "Ошибка записи файла: " .. tostring(writeErrorMessage)
  end

  if not closeSuccess then
    return false,
      "Ошибка закрытия файла: " .. tostring(closeError)
  end

  if not quiet then
    io.write("Резервная копия сохранена: ", fileName, "\n")
    io.write("Метка EEPROM: ", tostring(label), "\n")
    io.write("Размер прошивки: ", #bios, " байт\n")
  end

  return true
end

-- =========================================================
-- ЗАПИСЬ НОВОЙ ПРОШИВКИ
-- =========================================================

local function writeROM()
  local fileName = shell.resolve(args[1])

  if not fileName then
    return false, "Не удалось определить путь к файлу прошивки."
  end

  if fs.isDirectory(fileName) then
    return false, "Файл прошивки не может быть каталогом."
  end

  local file, reason = io.open(fileName, "rb")

  if not file then
    return false,
      "Не удалось открыть файл прошивки: " .. tostring(reason)
  end

  local readSuccess, bios = pcall(
    file.read,
    file,
    "*a"
  )

  local closeSuccess, closeError = pcall(
    file.close,
    file
  )

  if not readSuccess then
    return false,
      "Ошибка чтения файла: " .. tostring(bios)
  end

  if not closeSuccess then
    return false,
      "Ошибка закрытия файла: " .. tostring(closeError)
  end

  if type(bios) ~= "string" or #bios == 0 then
    return false, "Файл прошивки пуст или повреждён."
  end

  -- Проверяем доступный размер EEPROM.
  local sizeSuccess, capacity = pcall(
    eeprom.getSize
  )

  if sizeSuccess and type(capacity) == "number" then
    if #bios > capacity then
      return false,
        string.format(
          "Прошивка слишком большая: %d байт, доступно %d байт.",
          #bios,
          capacity
        )
    end
  end

  local address, oldLabel = getEEPROMInfo()

  if not quiet then
    io.write("Подготовка к записи EEPROM.\n")
    io.write("Устройство: ", address, "\n")
    io.write("Текущая метка: ", tostring(oldLabel), "\n")
    io.write("Размер прошивки: ", #bios, " байт\n")

    if not confirm(
      "ВНИМАНИЕ: текущая прошивка будет заменена!"
    ) then
      io.write("Операция отменена.\n")
      return true
    end

    io.write("Начинается запись EEPROM...\n")
    io.write("Не выключайте компьютер!\n")
  end

  -- =======================================================
  -- ЗАПИСЬ ПРОШИВКИ
  -- =======================================================

  local writeSuccess, writeReason = safeCall(
    eeprom.set,
    bios
  )

  if not writeSuccess then
    return false,
      "Не удалось записать EEPROM: " .. tostring(writeReason)
  end

  -- =======================================================
  -- ИЗМЕНЕНИЕ МЕТКИ
  -- =======================================================

  local label = args[2]

  if label == nil and not quiet then
    io.write(
      "Введите новую метку EEPROM.\n" ..
      "Оставьте поле пустым, чтобы сохранить старую метку.\n"
    )

    label = io.read()
  end

  if label and #label > 0 then
    local labelSuccess, labelReason = safeCall(
      eeprom.setLabel,
      label
    )

    if not labelSuccess then
      return false,
        "Прошивка записана, но не удалось изменить метку: " ..
        tostring(labelReason)
    end
  end

  -- =======================================================
  -- ПРОВЕРКА ЗАПИСИ
  -- =======================================================

  local verifySuccess, installedBIOS = safeCall(
    eeprom.get
  )

  if not verifySuccess then
    return false,
      "Прошивка записана, но проверить её не удалось: " ..
      tostring(installedBIOS)
  end

  if installedBIOS ~= bios then
    return false,
      "Проверка не пройдена: содержимое EEPROM отличается от исходного файла."
  end

  if not quiet then
    local _, newLabel = getEEPROMInfo()

    io.write("Прошивка успешно записана и проверена.\n")
    io.write("Новая метка: ", tostring(newLabel), "\n")
    io.write("EEPROM готова к использованию.\n")
  end

  return true
end

-- =========================================================
-- ВЫПОЛНЕНИЕ ОПЕРАЦИИ
-- =========================================================

local success, reason

if list then
  success, reason = printROM()
elseif read then
  success, reason = readROM()
else
  success, reason = writeROM()
end

if not success then
  writeError(reason)
  return 1
end

return 0
