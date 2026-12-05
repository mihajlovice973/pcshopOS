
-- =========================================================
-- pcshopOS: INSTALL — УСТАНОВКА ОПЕРАЦИОННОЙ СИСТЕМЫ
-- =========================================================
-- Назначение:
--   Выполняет установку pcshopOS на выбранное устройство.
--
-- Основные этапы:
--   1. Загрузка параметров установки.
--   2. Проверка доступной оперативной памяти.
--   3. Очистка памяти при необходимости.
--   4. Перенос системных файлов.
--   5. Назначение метки накопителю.
--   6. Настройка загрузочного устройства.
--   7. Предложение перезагрузки.
--
-- =========================================================

local computer = require("computer")

local VERSION = "1.1.0"
local MEMORY_LIMIT = 50000

local unpack = table.unpack or unpack

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write(
    "Установщик pcshopOS: ошибка: ",
    tostring(message),
    "\n"
  )
end

local function printInfo(message)
  io.write("[pcshopOS] ", message, "\n")
end

-- =========================================================
-- ЗАГРУЗКА ОСНОВНЫХ ПАРАМЕТРОВ УСТАНОВКИ
-- =========================================================

local basic, reason = loadfile(
  "/lib/core/install_basics.lua",
  "bt",
  _G
)

if not basic then
  writeError(
    "не удалось загрузить параметры установки: " ..
    tostring(reason)
  )
  return 1
end

local basicSuccess, options = pcall(basic, ...)

if not basicSuccess then
  writeError(
    "ошибка подготовки установки: " ..
    tostring(options)
  )
  return 1
end

-- Пользователь мог отменить установку.
if not options then
  return
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if type(options) ~= "table" then
  writeError("получены некорректные параметры установки.")
  return 1
end

if type(options.cp_args) ~= "table" then
  writeError("отсутствуют параметры переноса файлов.")
  return 1
end

-- =========================================================
-- ПРОВЕРКА ОПЕРАТИВНОЙ ПАМЯТИ
-- =========================================================

local memorySuccess, freeMemory = pcall(computer.freeMemory)

if not memorySuccess or type(freeMemory) ~= "number" then
  writeError("не удалось определить доступную оперативную память.")
  return 1
end

if freeMemory < MEMORY_LIMIT then
  printInfo("Недостаточно свободной памяти.")
  printInfo("Выполняется очистка памяти...")

  -- Сначала запускаем сборщик мусора.
  if type(collectgarbage) == "function" then
    pcall(collectgarbage, "collect")
  end

  -- Даём системе время освободить дополнительные ресурсы.
  for _ = 1, 20 do
    os.sleep(0)
  end

  local checkSuccess, remainingMemory =
    pcall(computer.freeMemory)

  if checkSuccess and type(remainingMemory) == "number" then
    printInfo(
      "Свободная память: " ..
      tostring(remainingMemory) ..
      " байт."
    )
  end
end

-- =========================================================
-- ЗАГРУЗКА МОДУЛЯ ПЕРЕНОСА ФАЙЛОВ
-- =========================================================

local transferSuccess, transfer = pcall(
  require,
  "tools/transfer"
)

if not transferSuccess then
  writeError(
    "не удалось загрузить модуль переноса файлов: " ..
    tostring(transfer)
  )
  return 1
end

if type(transfer) ~= "table"
  or type(transfer.batch) ~= "function" then

  writeError("модуль переноса файлов имеет неверный формат.")
  return 1
end

-- =========================================================
-- ПЕРЕНОС СИСТЕМНЫХ ФАЙЛОВ
-- =========================================================

local total = #options.cp_args

printInfo("Начало установки pcshopOS.")
printInfo("Количество операций переноса: " .. tostring(total))

for index, inst in ipairs(options.cp_args) do
  if type(inst) ~= "table" then
    writeError(
      "некорректные параметры переноса №" ..
      tostring(index)
    )
    return 1
  end

  printInfo(
    "Выполняется операция " ..
    tostring(index) ..
    " из " ..
    tostring(total) ..
    "..."
  )

  local success, exitCode = pcall(
    transfer.batch,
    unpack(inst)
  )

  if not success then
    writeError(
      "сбой операции переноса №" ..
      tostring(index) ..
      ": " ..
      tostring(exitCode)
    )
    return 1
  end

  if exitCode ~= nil and exitCode ~= 0 then
    writeError(
      "операция переноса №" ..
      tostring(index) ..
      " завершилась с кодом: " ..
      tostring(exitCode)
    )
    return exitCode
  end
end

-- =========================================================
-- ЗАВЕРШЕНИЕ УСТАНОВКИ
-- =========================================================

printInfo("Установка pcshopOS успешно завершена!")

-- =========================================================
-- НАЗНАЧЕНИЕ МЕТКИ УСТРОЙСТВУ
-- =========================================================

if options.setlabel then
  if not options.target
    or not options.target.dev
    or type(options.target.dev.setLabel) ~= "function" then

    writeError("невозможно назначить метку: устройство недоступно.")
  else
    local success, result = pcall(
      options.target.dev.setLabel,
      options.label
    )

    if success then
      printInfo("Метка устройства установлена.")
    else
      writeError(
        "не удалось установить метку устройства: " ..
        tostring(result)
      )
    end
  end
end

-- =========================================================
-- НАСТРОЙКА ЗАГРУЗОЧНОГО УСТРОЙСТВА
-- =========================================================

if options.setboot then
  if not options.target
    or not options.target.dev
    or type(options.target.dev.address) ~= "string" then

    writeError("невозможно определить адрес загрузочного устройства.")
  else
    local address = options.target.dev.address

    local success, result = pcall(
      computer.setBootAddress,
      address
    )

    if success and result then
      printInfo(
        "Загрузочное устройство настроено: " ..
        tostring(address)
      )
    else
      writeError(
        "не удалось настроить загрузочное устройство: " ..
        tostring(result or "операция отклонена")
      )
    end
  end
end

-- =========================================================
-- ПРЕДЛОЖЕНИЕ ПЕРЕЗАГРУЗКИ
-- =========================================================

if options.reboot then
  io.write("Перезагрузить компьютер сейчас? [Д/н] ")

  local answer = io.read() or ""

  -- Убираем пробелы по краям.
  answer = answer:match("^%s*(.-)%s*$")

  -- Пустой ответ означает согласие.
  if answer == "" then
    answer = "д"
  end

  local first = answer:sub(1, 1):lower()

  if first == "д" or first == "y" then
    printInfo("Выполняется перезагрузка компьютера...")
    computer.shutdown(true)
    return 0
  end

  printInfo("Перезагрузка отменена.")
end

-- =========================================================
-- ВОЗВРАТ В КОМАНДНУЮ ОБОЛОЧКУ
-- =========================================================

printInfo("Возврат в командную оболочку.")

return 0
