
local computer = require("computer")
local shell = require("shell")
local fs = require("filesystem")
local component = require("component")

local args, options = shell.parse(...)

options = options or {}
args = args or {}

-- Справка.
if options.help then
  io.write([[Использование: install [ПАРАМЕТРЫ]...

  --from=АДРЕС       установить файловую систему с указанного устройства
                     по умолчанию: список устройств и выбор пользователя
  --to=АДРЕС         установить систему на указанное устройство
  --fromDir=ПУТЬ     использовать указанный каталог источника
  --root=ПУТЬ        каталог назначения внутри целевой файловой системы
  --toDir=ПУТЬ       альтернативное имя параметра --root
  -u, --update       интерактивное обновление файлов
  --label            фильтр по метке источника
  --nosetlabel       не устанавливать метку целевого устройства
  --nosetboot        не использовать устройство для загрузки
  --noreboot         не перезагружать компьютер после установки

]])
  return nil
end

local utils_path = "/lib/core/install_utils.lua"
local utils

local function reportError(message)
  io.stderr:write(tostring(message) .. "\n")
end

local function loadUtils()
  if utils then
    return utils
  end

  local loader, reason = loadfile(utils_path, "bt", _G)

  if not loader then
    reportError(
      "Не удалось загрузить установочную библиотеку: " ..
      tostring(reason)
    )
    os.exit(1)
  end

  utils = loader()
  return utils
end

-- Корневая файловая система.
local rootfs = fs.get("/")

if not rootfs then
  reportError("Корневая файловая система не найдена. Установка невозможна.")
  os.exit(1)
end

-- Метка источника.
local label = args[1] or options.label
options.label = label

-- Определение источника.
local source_filter = options.from
local source_filter_dev

if source_filter then
  local from_path = shell.resolve(source_filter)

  if fs.isDirectory(from_path) then
    source_filter_dev = fs.get(from_path)

    if not source_filter_dev then
      reportError("Не удалось определить файловую систему источника: " .. source_filter)
      os.exit(1)
    end

    source_filter = source_filter_dev.address
    options.from = from_path
  end
end

-- Определение назначения.
local target_filter = options.to
local target_filter_dev

if target_filter then
  local to_path = shell.resolve(target_filter)

  if fs.isDirectory(to_path) then
    target_filter_dev = fs.get(to_path)

    if not target_filter_dev then
      reportError("Не удалось определить целевую файловую систему: " .. target_filter)
      os.exit(1)
    end

    target_filter = target_filter_dev.address
    options.to = to_path
  end
end

local sources = {}
local targets = {}

-- Временная файловая система не выбирается автоматически.
local tmpAddress = computer.tmpAddress()

-- Получение списка подключённых компонентов файловой системы.
-- component.list() возвращает итератор, поэтому создаём таблицу адресов.
local components = {}

for address in component.list("filesystem") do
  components[address] = true
end

-- Получение подключённых файловых систем и их точек монтирования.
local devices = {}

for dev, path in fs.mounts() do
  if dev and dev.address and components[dev.address] then
    local known = devices[dev]

    if not known or #path < #known then
      devices[dev] = path
    end
  end
end

-- Исключаем файловую систему /dev, если она не является корневой.
local dev_dev = fs.get("/dev")

if dev_dev and dev_dev ~= rootfs then
  devices[dev_dev] = nil
end

-- Проверка режима только для чтения.
local function isReadOnly(dev)
  local success, result = pcall(dev.isReadOnly)

  if not success then
    return true
  end

  return result == true
end

-- Проверка доступности содержимого каталога.
local function hasContents(path)
  local success, iterator = pcall(fs.list, path)

  if not success or type(iterator) ~= "function" then
    return false
  end

  local ok, entry = pcall(iterator)

  return ok and entry ~= nil
end

-- Получение метки устройства.
local function getLabel(dev)
  local success, result = pcall(dev.getLabel)

  if success then
    return result
  end

  return nil
end

-- Чтение файла настроек .prop.
local function readProperties(path)
  local prop = {}
  local prop_path = fs.concat(path, ".prop")

  if not fs.exists(prop_path) then
    return prop
  end

  local handle, reason = fs.open(prop_path, "r")

  if not handle then
    reportError(
      "Не удалось открыть файл настроек " ..
      prop_path .. ": " .. tostring(reason)
    )

    return {ignore = true}
  end

  local success, data = pcall(function()
    return handle:read(math.maxinteger or math.huge)
  end)

  pcall(handle.close)

  if not success or type(data) ~= "string" then
    reportError("Не удалось прочитать файл настроек: " .. prop_path)
    return {ignore = true}
  end

  local loader, load_reason = load(
    "return " .. data,
    "=" .. prop_path,
    "t",
    _G
  )

  if not loader then
    reportError(
      "Файл настроек повреждён: " ..
      prop_path .. ": " .. tostring(load_reason)
    )

    return {ignore = true}
  end

  local executed, result = pcall(loader)

  if not executed or type(result) ~= "table" then
    reportError("Некорректное содержимое файла настроек: " .. prop_path)
    return {ignore = true}
  end

  return result
end

-- Поиск целевых устройств.
for dev, path in pairs(devices) do
  local address = dev.address

  local install_path =
    dev == target_filter_dev and options.to or path

  local specified =
    target_filter and
    address:find(target_filter, 1, true) == 1

  if isReadOnly(dev) then
    if specified then
      reportError(
        "Невозможно установить систему на " ..
        tostring(options.to) ..
        ": устройство доступно только для чтения."
      )

      os.exit(1)
    end
  elseif
    specified or
    (
      not source_filter and
      not target_filter and
      address ~= tmpAddress
    )
  then
    table.insert(targets, {
      dev = dev,
      path = install_path,
      specified = specified
    })
  end
end

local target = targets[1]

-- Если цель только одна, исключаем её из списка источников.
if #targets == 1 then
  devices[targets[1].dev] = nil
end

-- Поиск источников установки.
for dev, path in pairs(devices) do
  local address = dev.address

  local install_path =
    dev == source_filter_dev and options.from or path

  local specified =
    source_filter and
    address:find(source_filter, 1, true) == 1

  local valid_source =
    hasContents(install_path)

  local allowed_source =
    specified or
    (
      not source_filter and
      address ~= tmpAddress and
      not (
        address == rootfs.address and
        not isReadOnly(rootfs)
      )
    )

  if valid_source and allowed_source then
    local prop = readProperties(path)

    if not prop.ignore then
      local device_label = prop.label or getLabel(dev) or ""

      if not label or
        (
          type(device_label) == "string" and
          label:lower() == device_label:lower()
        )
      then
        table.insert(sources, {
          dev = dev,
          path = install_path,
          prop = prop,
          specified = specified
        })
      end
    end
  end
end

-- Выбор источника установки.
local source = sources[1]

if #sources ~= 1 then
  local helper = loadUtils()
  source = helper("select", "sources", options, sources)
end

if not source then
  return
end

-- Настройки установки.
local source_prop = source.prop or {}

options = {
  from = source.path .. "/",

  fromDir = fs.canonical(
    options.fromDir or source_prop.fromDir or ""
  ),

  root = fs.canonical(
    options.root or options.toDir or source_prop.root or ""
  ),

  update = options.update or options.u,

  label = source_prop.label or label,

  setlabel = not (
    options.nosetlabel or options.nolabelset
  ) and source_prop.setlabel,

  setboot = not (
    options.nosetboot or options.noboot
  ) and source_prop.setboot,

  reboot = not options.noreboot and source_prop.reboot
}

local source_display =
  options.label or
  getLabel(source.dev) or
  source.path

-- Исключение источника из списка целевых устройств.
for index, entry in ipairs(targets) do
  if entry.dev == source.dev then
    table.remove(targets, index)
    target = targets[1]
    break
  end
end

-- Выбор целевого устройства.
if #targets ~= 1 then
  if #sources == 1 then
    io.write(
      tostring(source_display),
      " выбрано в качестве источника установки.\n"
    )
  end

  local helper = loadUtils()
  target = helper("select", "targets", options, targets)
end

if not target then
  return
end

options.to = target.path .. "/"

-- Формирование пути источника.
local function resolveFrom(path)
  return fs.concat(options.from, options.fromDir) .. "/" .. path
end

local fullTargetPath = fs.concat(options.to, options.root)

-- Формирование аргументов копирования.
local transfer_args = {
  {
    {
      resolveFrom("."),
      fullTargetPath
    },

    {
      cmd = "cp",
      r = true,
      v = true,
      x = true,
      u = options.update,
      i = options.update,
      skip = {
        resolveFrom(".prop")
      }
    }
  }
}

-- Обработка файлов и каталогов, которые нельзя перезаписывать.
if type(source_prop.noclobber) == "table" and
  #source_prop.noclobber > 0 then

  local noclobber_opts = {
    cmd = "cp",
    v = true,
    n = true
  }

  for _, noclobber in ipairs(source_prop.noclobber) do
    if type(noclobber) == "string" then
      local noclobberFrom = resolveFrom(noclobber)
      local noclobberTo = fs.concat(fullTargetPath, noclobber)

      table.insert(
        transfer_args[1][2].skip,
        noclobberFrom
      )

      table.insert(
        transfer_args,
        {
          {
            noclobberFrom,
            noclobberTo
          },
          noclobber_opts
        }
      )
    end
  end
end

-- Отображение выбранных устройств.
local special_target = ""

if #targets > 1 or target_filter or source_filter then
  special_target = " в " .. transfer_args[1][1][2]
end

-- Подтверждение установки.
io.write(
  "Установить pcshopOS: ",
  tostring(source_display),
  special_target,
  "? [Y/n] "
)

local answer = io.read()

if answer == nil then
  answer = "n"
end

answer = tostring(answer):match("^%s*(.-)%s*$")

-- Пустой ответ означает согласие.
if answer ~= "" and not answer:match("^[Yy]") then
  io.write("Установка отменена.\n")
  os.exit(0)
end

-- Специальный установочный сценарий.
local installer_path = options.from .. "/.install"

if fs.exists(installer_path) then
  local installer, reason = loadfile(
    installer_path,
    "bt",
    setmetatable({
      install = options
    }, {
      __index = _G
    })
  )

  if not installer then
    reportError(
      "Не удалось загрузить установочный сценарий: " ..
      tostring(reason)
    )

    os.exit(1)
  end

  local success, result = pcall(installer)

  if not success then
    reportError(
      "Ошибка выполнения установочного сценария: " ..
      tostring(result)
    )

    os.exit(1)
  end

  os.exit(result or 0)
end

-- Передача параметров основному механизму установки.
options.cp_args = transfer_args
options.target = target

return options
