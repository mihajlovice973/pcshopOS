
-- =========================================================
-- pcshopOS: BOOT — УПРАВЛЕНИЕ ФАЙЛОВЫМИ СИСТЕМАМИ
-- =========================================================
-- Назначение:
--   Обнаружение подключённых файловых систем.
--   Автоматическое монтирование накопителей.
--   Отключение файловых систем при удалении устройств.
--   Обработка автоматического запуска autorun.
--
-- Используемые компоненты:
--   filesystem — файловая система.
--   computer   — системные функции компьютера.
--
-- Основные возможности:
--   Автоматическое подключение накопителей в /mnt.
--   Проверка уникальности точек монтирования.
--   Перенос автозапуска до завершения инициализации.
--   Защита от ошибок при отключении оборудования.
--
-- =========================================================

local event = require("event")
local fs = require("filesystem")
local shell = require("shell")
local computer = require("computer")

-- Адрес временной файловой системы компьютера.
local temporaryAddress = computer.tmpAddress()

-- Очередь отложенного автоматического запуска.
local pendingAutoruns = {}

-- =========================================================
-- СОЗДАНИЕ УНИКАЛЬНОЙ ТОЧКИ МОНТИРОВАНИЯ
-- =========================================================

local function createMountPath(address)

  -- Начинаем с первых трёх символов адреса.
  local name = address:sub(1, 3)

  -- Постепенно увеличиваем имя,
  -- пока не найдём свободный путь.
  while fs.exists(fs.concat("/mnt", name))
    and #name < #address do

    name = address:sub(1, #name + 1)
  end

  -- Если занято даже полное имя адреса,
  -- добавляем числовой суффикс.
  local baseName = name
  local index = 1

  while fs.exists(fs.concat("/mnt", name)) do
    name = baseName .. "-" .. index
    index = index + 1
  end

  return fs.concat("/mnt", name)
end

-- =========================================================
-- ПОИСК СКРИПТА АВТОМАТИЧЕСКОГО ЗАПУСКА
-- =========================================================

local function findAutorun(mountPath)

  -- Проверяем стандартный файл autorun.lua.
  local file = shell.resolve(
    fs.concat(mountPath, "autorun"),
    "lua"
  )

  -- Если его нет, проверяем скрытый вариант.
  if not file then
    file = shell.resolve(
      fs.concat(mountPath, ".autorun"),
      "lua"
    )
  end

  return file
end

-- =========================================================
-- ЗАПУСК ОТЛОЖЕННЫХ СКРИПТОВ
-- =========================================================

local function executeAutorun(run)

  -- Запускаем скрипт с обработчиком ошибок системы.
  xpcall(
    shell.execute,
    event.onError,
    table.unpack(run)
  )
end

-- =========================================================
-- ОБРАБОТКА ПОДКЛЮЧЕНИЯ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local function onComponentAdded(_, address, componentType)

  -- Нас интересуют только файловые системы.
  if componentType ~= "filesystem" then
    return
  end

  -- Не монтируем временную файловую систему.
  if address == temporaryAddress then
    return
  end

  -- -------------------------------------------------------
  -- ПОЛУЧЕНИЕ ПРОКСИ УСТРОЙСТВА
  -- -------------------------------------------------------

  -- Защищаемся от отключения устройства
  -- непосредственно во время обращения к нему.
  local proxySuccess, proxy = pcall(
    fs.proxy,
    address
  )

  if not proxySuccess or not proxy then
    return
  end

  -- -------------------------------------------------------
  -- СОЗДАНИЕ ТОЧКИ МОНТИРОВАНИЯ
  -- -------------------------------------------------------

  local mountPath = createMountPath(address)

  -- -------------------------------------------------------
  -- МОНТИРОВАНИЕ ФАЙЛОВОЙ СИСТЕМЫ
  -- -------------------------------------------------------

  local mountSuccess = pcall(
    fs.mount,
    proxy,
    mountPath
  )

  -- Если монтирование завершилось ошибкой,
  -- дальнейшая обработка устройства невозможна.
  if not mountSuccess then
    return
  end

  -- -------------------------------------------------------
  -- ПРОВЕРКА РАЗРЕШЕНИЯ АВТОЗАПУСКА
  -- -------------------------------------------------------

  local autorunEnabled = true

  -- Если конфигурация существует,
  -- используем установленную политику автозапуска.
  if fs.exists("/etc/filesystem.cfg") then

    local configSuccess, enabled = pcall(
      fs.isAutorunEnabled
    )

    autorunEnabled = configSuccess and enabled or false
  end

  if not autorunEnabled then
    return
  end

  -- -------------------------------------------------------
  -- ПОИСК AUTORUN
  -- -------------------------------------------------------

  local autorunSuccess, file = pcall(
    findAutorun,
    mountPath
  )

  if not autorunSuccess or not file then
    return
  end

  -- -------------------------------------------------------
  -- ПОДГОТОВКА АВТОМАТИЧЕСКОГО ЗАПУСКА
  -- -------------------------------------------------------

  local run = {
    file,
    _ENV,
    proxy
  }

  -- Пока система загружается,
  -- помещаем скрипт в очередь.
  if pendingAutoruns then

    table.insert(
      pendingAutoruns,
      run
    )

  else

    -- После завершения инициализации
    -- запускаем скрипт немедленно.
    executeAutorun(run)
  end
end

-- =========================================================
-- ОБРАБОТКА ОТКЛЮЧЕНИЯ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

local function onComponentRemoved(_, address, componentType)

  -- Нас интересуют только файловые системы.
  if componentType ~= "filesystem" then
    return
  end

  -- -------------------------------------------------------
  -- ПРОВЕРКА ТЕКУЩЕЙ РАБОЧЕЙ ДИРЕКТОРИИ
  -- -------------------------------------------------------

  local cwdSuccess, workingDirectory = pcall(
    shell.getWorkingDirectory
  )

  if cwdSuccess and workingDirectory then

    -- Получаем файловую систему рабочей директории.
    local fsSuccess, currentFilesystem = pcall(
      fs.get,
      workingDirectory
    )

    -- Если рабочая директория находилась
    -- на отключённом накопителе,
    -- возвращаем пользователя в корень.
    if fsSuccess
      and currentFilesystem
      and currentFilesystem.address == address then

      pcall(
        shell.setWorkingDirectory,
        "/"
      )
    end
  end

  -- -------------------------------------------------------
  -- ОТМОНТИРОВАНИЕ ФАЙЛОВОЙ СИСТЕМЫ
  -- -------------------------------------------------------

  pcall(
    fs.umount,
    address
  )
end

-- =========================================================
-- ЗАВЕРШЕНИЕ ИНИЦИАЛИЗАЦИИ СИСТЕМЫ
-- =========================================================

local function onSystemInit()

  -- Сохраняем ссылку на очередь.
  local autoruns = pendingAutoruns

  -- Выполняем все отложенные скрипты.
  if autoruns then

    for _, run in ipairs(autoruns) do
      executeAutorun(run)
    end
  end

  -- Освобождаем очередь.
  -- Последующие подключения будут запускаться
  -- непосредственно после обнаружения устройства.
  pendingAutoruns = nil

  -- Снимаем обработчик после однократного выполнения.
  return false
end

-- =========================================================
-- РЕГИСТРАЦИЯ СИСТЕМНЫХ ОБРАБОТЧИКОВ
-- =========================================================

event.listen("init", onSystemInit)

event.listen(
  "component_added",
  onComponentAdded
)

event.listen(
  "component_removed",
  onComponentRemoved
)

-- =========================================================
-- ЗАГРУЗКА РАСШИРЕННОЙ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================

require("package").delay(
  fs,
  "/lib/core/full_filesystem.lua"
)

-- =========================================================
-- УПРАВЛЕНИЕ ФАЙЛОВЫМИ СИСТЕМАМИ АКТИВИРОВАНО
-- =========================================================
