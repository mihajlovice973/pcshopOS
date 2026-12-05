
-- =========================================================
-- pcshopOS: MOUNT — МОНТИРОВАНИЕ ФАЙЛОВЫХ СИСТЕМ
-- =========================================================
-- Назначение:
--   Подключение файловых систем и создание точек монтирования.
--
-- Использование:
--   mount
--   mount [ПАРАМЕТРЫ] <устройство> <путь>
--
-- Параметры:
--   -r, --ro       Подключить только для чтения.
--   --bind         Создать bind-точку (каталог в каталог).
--   -h, --help     Показать справку.
--   --version      Показать версию.
--
-- Устройство:
--   Метка файловой системы;
--   Адрес компонента (можно сокращённый);
--   Путь к каталогу при использовании --bind.
--
-- =========================================================

local fs = require("filesystem")
local shell = require("shell")

local VERSION = "1.1.0"

-- =========================================================
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
-- =========================================================

local function writeError(message)
  io.stderr:write("mount: ошибка: ", tostring(message), "\n")
end

local function showVersion()
  io.write("mount для pcshopOS, версия ", VERSION, "\n")
end

-- =========================================================
-- СПРАВКА
-- =========================================================

local function usage()
  io.write([[
Использование:
  mount
  mount [ПАРАМЕТРЫ] <устройство> <путь>

Назначение:
  Подключение файловых систем и создание точек монтирования.
  Без аргументов показывает текущие точки монтирования.

Параметры:
  -r, --ro       Подключить файловую систему только для чтения.
  --bind         Создать bind-точку монтирования (каталог в каталог).
  -h, --help     Показать эту справку.
  --version      Показать версию команды.

Аргументы:
  устройство     Метка, адрес компонента или путь к каталогу
                 (для --bind).
  путь           Каталог, в который будет подключена файловая система.

Примеры:
  mount
  mount 12345678 /mnt
  mount -r 12345678 /media
  mount --bind /home/user /backup

Примечание:
  Несколько параметров можно использовать одновременно.
]])
end

-- =========================================================
-- РАЗБОР АРГУМЕНТОВ
-- =========================================================

local args, opts = shell.parse(...)

opts.readonly = opts.r or opts.ro or opts.readonly

if opts.h or opts.help then
  usage()
  return 0
end

if opts.version then
  showVersion()
  return 0
end

-- Проверка неподдерживаемых параметров.
local allowedOptions = {
  r = true,
  ro = true,
  readonly = true,
  bind = true,
}

for name in pairs(opts) do
  if not allowedOptions[name] then
    writeError("неизвестный параметр: --" .. tostring(name))
    io.write("Используйте mount --help для справки.\n")
    return 1
  end
end

-- =========================================================
-- ВЫВОД ТЕКУЩИХ ТОЧЕК МОНТИРОВАНИЯ
-- =========================================================

local function printMounts()
  local mounts = {}

  local success, reason = pcall(function()
    for proxy, path in fs.mounts() do
      local address = proxy.address or "неизвестно"

      local readOnly = false
      local label = address

      local status, result = pcall(proxy.isReadOnly)
      if status then
        readOnly = result
      end

      status, result = pcall(proxy.getLabel)
      if status and result then
        label = result
      end

      local device = {
        address = address,
        mountPath = path,
        mode = readOnly and "только чтение" or "чтение/запись",
        label = tostring(label),
      }

      mounts[address] = mounts[address] or {}
      table.insert(mounts[address], device)
    end
  end)

  if not success then
    writeError("не удалось получить список файловых систем: " .. tostring(reason))
    return false
  end

  local devices = {}

  for address, entries in pairs(mounts) do
    devices[#devices + 1] = {
      address = address,
      entries = entries,
    }
  end

  table.sort(devices, function(a, b)
    return a.address < b.address
  end)

  if #devices == 0 then
    io.write("Нет подключённых файловых систем.\n")
    return true
  end

  io.write(string.format(
    "%-12s %-18s %-18s %s\n",
    "УСТРОЙСТВО",
    "ТОЧКА МОНТИРОВАНИЯ",
    "РЕЖИМ",
    "МЕТКА"
  ))

  io.write(string.rep("-", 75), "\n")

  for _, device in ipairs(devices) do
    table.sort(device.entries, function(a, b)
      return a.mountPath < b.mountPath
    end)

    for _, entry in ipairs(device.entries) do
      io.write(string.format(
        "%-12s %-18s %-18s %s\n",
        entry.address:sub(1, 12),
        tostring(entry.mountPath),
        entry.mode,
        entry.label
      ))
    end
  end

  return true
end

-- =========================================================
-- МОНТИРОВАНИЕ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local function doMount()
  local device = args[1]
  local target = shell.resolve(args[2])

  if type(device) ~= "string" or device == "" then
    writeError("не указано устройство.")
    return 1
  end

  if type(target) ~= "string" or target == "" then
    writeError("не указан путь монтирования.")
    return 1
  end

  -- Получение прокси файловой системы.
  local success, proxy, reason = pcall(
    fs.proxy,
    device,
    opts
  )

  if not success then
    writeError("ошибка получения устройства: " .. tostring(proxy))
    return 1
  end

  if not proxy then
    writeError("не удалось найти устройство: " .. tostring(reason))
    return 1
  end

  -- Подключение файловой системы.
  local mountSuccess, result, mountReason = pcall(
    fs.mount,
    proxy,
    target
  )

  if not mountSuccess then
    writeError("ошибка монтирования: " .. tostring(result))
    return 2
  end

  if not result then
    writeError("не удалось подключить файловую систему: " .. tostring(mountReason))
    return 2
  end

  io.write(
    "Файловая система успешно подключена: ",
    target,
    "\n"
  )

  return 0
end

-- =========================================================
-- ГЛАВНАЯ ЛОГИКА
-- =========================================================

if #args == 0 then
  if next(opts) then
    writeError("параметры указаны без устройства.")
    usage()
    return 1
  end

  return printMounts() and 0 or 1
end

if #args == 2 then
  return doMount()
end

writeError("неверное количество аргументов: " .. tostring(#args))
usage()

return 1
