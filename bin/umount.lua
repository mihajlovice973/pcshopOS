
-- =========================================================
-- pcshopOS: UMOUNT — ОТКЛЮЧЕНИЕ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================
-- Назначение:
--   Безопасное отключение подключённой файловой системы.
--
-- Использование:
--   umount ПУТЬ
--   umount -a АДРЕС_ИЛИ_МЕТКА
--
-- Параметры:
--   -a             Поиск по адресу или метке устройства.
--   -h, --help     Показать справку.
--   -V, --version  Показать версию.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, options = shell.parse(...)

-- =========================================================
-- СПРАВКА
-- =========================================================

if options.h or options.help then
  io.write("Использование: umount [-a] ПУТЬ\n\n")

  io.write("Назначение:\n")
  io.write("  Отключает подключённую файловую систему.\n\n")

  io.write("Параметры:\n")
  io.write("  -a             Поиск по адресу или метке устройства.\n")
  io.write("  -h, --help     Показать справку.\n")
  io.write("  -V, --version  Показать версию.\n\n")

  io.write("Примеры:\n")
  io.write("  umount /mnt/usb\n")
  io.write("  umount -a e2f12345\n")

  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if options.V or options.version then
  io.write("umount — pcshopOS v" .. VERSION .. "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА АРГУМЕНТОВ
-- =========================================================

if #args ~= 1 then
  io.stderr:write(
    "umount: необходимо указать один путь, адрес или метку\n"
  )

  io.write("Использование: umount [-a] ПУТЬ\n")

  return 1
end

local target = args[1]

-- =========================================================
-- ПОИСК ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local mountTarget
local searchSuccess, proxy, reason

if options.a then

  -- Поиск устройства по адресу или метке.
  searchSuccess, proxy, reason = pcall(
    fs.proxy,
    target
  )

  if not searchSuccess then
    io.stderr:write(
      "umount: ошибка поиска устройства: ",
      tostring(proxy),
      "\n"
    )

    return 1
  end

  if proxy then
    mountTarget = proxy.address
  end

else

  -- Разрешение относительного пути.
  local resolveSuccess, path = pcall(
    shell.resolve,
    target
  )

  if not resolveSuccess then
    io.stderr:write(
      "umount: ошибка обработки пути: ",
      tostring(path),
      "\n"
    )

    return 1
  end

  -- Поиск файловой системы по пути.
  searchSuccess, proxy, reason = pcall(
    fs.get,
    path
  )

  if not searchSuccess then
    io.stderr:write(
      "umount: ошибка поиска файловой системы: ",
      tostring(proxy),
      "\n"
    )

    return 1
  end

  if proxy then

    -- reason содержит фактический путь монтирования.
    mountTarget = reason

    -- Проверяем, является ли путь точкой монтирования.
    if mountTarget ~= path then
      io.stderr:write(
        "umount: указанный путь не является точкой монтирования\n"
      )

      return 1
    end
  end
end

-- =========================================================
-- ПРОВЕРКА РЕЗУЛЬТАТА ПОИСКА
-- =========================================================

if not proxy then
  io.stderr:write(
    "umount: файловая система не найдена: ",
    tostring(reason or target),
    "\n"
  )

  return 1
end

-- Проверяем адрес устройства.
if type(mountTarget) ~= "string"
  or mountTarget == "" then

  io.stderr:write(
    "umount: не удалось определить адрес устройства\n"
  )

  return 1
end

-- =========================================================
-- ОТКЛЮЧЕНИЕ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local unmountSuccess, result, unmountReason = pcall(
  fs.umount,
  mountTarget
)

-- Обработка системного исключения.
if not unmountSuccess then
  io.stderr:write(
    "umount: системная ошибка отключения: ",
    tostring(result),
    "\n"
  )

  return 1
end

-- Проверка результата операции.
if not result then
  io.stderr:write(
    "umount: не удалось отключить файловую систему: ",
    tostring(unmountReason or "операция отклонена"),
    "\n"
  )

  return 1
end

-- =========================================================
-- УСПЕШНОЕ ЗАВЕРШЕНИЕ
-- =========================================================

if options.a then
  io.write(
    "Файловая система успешно отключена.\n",
    "Адрес устройства: ",
    mountTarget,
    "\n"
  )
else
  io.write(
    "Файловая система успешно отключена.\n",
    "Точка монтирования: ",
    target,
    "\n"
  )
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
