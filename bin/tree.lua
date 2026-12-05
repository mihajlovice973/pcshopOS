
-- =========================================================
-- pcshopOS: TREE — ПРОСМОТР СТРУКТУРЫ ФАЙЛОВОЙ СИСТЕМЫ
-- =========================================================
-- Назначение:
--   Рекурсивное отображение каталогов и файлов.
--
-- Использование:
--   tree [ПАРАМЕТРЫ] [ПУТЬ]...
--
-- Параметры:
--   -a, --all             Показывать скрытые файлы.
--       --full-time       Полный формат даты и времени.
--   -h, --human-readable  Человекочитаемый размер (1024).
--       --si              Человекочитаемый размер (1000).
--       --level=ЧИСЛО     Ограничить глубину обхода.
--       --color=РЕЖИМ     Управление цветным выводом:
--                         auto, always, never.
--   -l                    Подробный формат.
--   -f                    Показывать полный путь.
--   -i                    Не рисовать линии дерева.
--   -p                    Добавлять "/" к каталогам.
--   -Q, --quote           Брать имена в кавычки.
--   -r, --reverse         Обратная сортировка.
--   -S                    Сортировка по размеру.
--   -t                    Сначала новые файлы.
--   -X                    Сортировка по расширению.
--   -C                    Не показывать статистику.
--   -R                    Учитывать корневые каталоги.
--   -h, --help            Показать справку.
--   -V, --version         Показать версию.
--
-- Совместимость:
--   OpenComputers / OpenOS / pcshopOS.
--
-- =========================================================

local computer = require("computer")
local shell = require("shell")
local fs = require("filesystem")
local tx = require("transforms")
local text = require("text")

-- =========================================================
-- НАСТРОЙКИ
-- =========================================================

local VERSION = "1.1.0"

local args, opts = shell.parse(...)

-- =========================================================
-- СЛУЖЕБНЫЕ ФУНКЦИИ
-- =========================================================

local function die(...)
  io.stderr:write("tree: ")
  io.stderr:write(...)
  io.stderr:write("\n")
  os.exit(1)
end

local function safeCall(func, ...)
  local success, result = pcall(func, ...)

  if not success then
    return nil, result
  end

  return result
end

-- =========================================================
-- СПРАВКА
-- =========================================================

if opts.help or opts.h then
  io.write([[
Использование: tree [ПАРАМЕТРЫ] [ПУТЬ]...

Назначение:
  Показывает структуру каталогов и файлов рекурсивно.

Параметры:
  -a, --all             Показывать скрытые файлы.
      --full-time       Полная дата и время.
  -h, --human-readable  Размеры в единицах 1024.
      --si              Размеры в единицах 1000.
      --level=ЧИСЛО     Ограничить глубину обхода.
      --color=РЕЖИМ     Цветной вывод: auto, always, never.
  -l                    Подробная информация о файлах.
  -f                    Показывать полный путь.
  -i                    Отключить линии дерева.
  -p                    Добавлять "/" к каталогам.
  -Q, --quote           Кавычки вокруг имён.
  -r, --reverse         Обратная сортировка.
  -S                    Сортировка по размеру.
  -t                    Сначала новые файлы.
  -X                    Сортировка по расширению.
  -C                    Не показывать статистику.
  -R                    Учитывать корневые каталоги.
  -h, --help            Показать эту справку.
  -V, --version         Показать версию.

Примеры:
  tree
  tree /etc
  tree -a /home
  tree -l -h /var
  tree --level=3 /
  tree --color=always /etc
  tree -S /home

Примечание:
  По умолчанию скрытые файлы не отображаются.
  Без указания пути используется текущий каталог.
]])

  return 0
end

-- =========================================================
-- ВЕРСИЯ
-- =========================================================

if opts.V or opts.version then
  io.write("tree — pcshopOS v", VERSION, "\n")
  return 0
end

-- =========================================================
-- ПРОВЕРКА ПАРАМЕТРОВ
-- =========================================================

if #args == 0 then
  args[1] = "."
end

-- Глубина обхода.
opts.level = tonumber(opts.level) or math.huge

if opts.level < 1
  or opts.level ~= opts.level
  or opts.level == math.huge and opts.level ~= math.huge then
  die("глубина обхода должна быть положительным числом")
end

if opts.level ~= math.huge
  and opts.level ~= math.floor(opts.level) then
  die("глубина обхода должна быть целым числом")
end

-- Режим цветного вывода.
opts.color = opts.color or "auto"

if opts.color == "auto" then
  opts.color = io.stdout.tty and "always" or "never"
end

if opts.color ~= "always"
  and opts.color ~= "never" then
  die("неверный режим цвета: используйте auto, always или never")
end

-- =========================================================
-- ПРОВЕРКА СИСТЕМНОГО ТАЙМЕРА
-- =========================================================

local lastYield = safeCall(computer.uptime) or 0

local function yieldopt()
  local current = safeCall(computer.uptime)

  if current and current - lastYield > 2 then
    lastYield = current
    os.sleep(0)
  end
end

-- =========================================================
-- ИТЕРАТОР С ПРЕДВАРИТЕЛЬНЫМ ПРОСМОТРОМ
-- =========================================================

local function peekable(iterator, state, var1)
  local nextItem = {iterator(state, var1)}

  return setmetatable({
    peek = function()
      return table.unpack(nextItem)
    end
  }, {
    __call = coroutine.wrap(function()
      while true do
        local item = nextItem

        nextItem = {
          iterator(state, nextItem[1])
        }

        coroutine.yield(table.unpack(item))

        if nextItem[1] == nil then
          break
        end
      end
    end)
  })
end

-- =========================================================
-- ФИЛЬТРАЦИЯ ФАЙЛОВ
-- =========================================================

local function filter(entry)
  return opts.a or entry:sub(1, 1) ~= "."
end

-- =========================================================
-- ПОЛУЧЕНИЕ ИНФОРМАЦИИ О ФАЙЛЕ
-- =========================================================

local function stat(path)
  local st = {}

  st.path = path
  st.name = safeCall(fs.name, path) or "/"

  st.sortName = st.name:gsub("^%.", "")

  st.time = safeCall(fs.lastModified, path) or 0

  st.isLink = safeCall(fs.isLink, path) or false

  st.isDirectory = safeCall(fs.isDirectory, path) or false

  st.size = st.isLink and 0
    or safeCall(fs.size, path)
    or 0

  st.extension = st.name:match("(%.[^.]+)$") or ""

  st.fs = safeCall(fs.get, path)

  return st
end

-- =========================================================
-- НАСТРОЙКА ЦВЕТОВ
-- =========================================================

local colorize

if opts.color == "always" then

  -- Используем системную переменную LS_COLORS.
  local colorData = os.getenv("LS_COLORS") or ""

  local colors = tx.foreach(
    text.split(colorData, {":"}, true),
    function(entry)
      local parts = text.split(entry, {"="}, true)

      return parts[2], parts[1]
    end
  )

  function colorize(entry)
    local color =
      entry.isLink and colors.ln
      or entry.isDirectory and colors.di
      or colors["*" .. entry.extension]
      or colors.fi
      or "0"

    return color
  end
end

-- =========================================================
-- ПОЛУЧЕНИЕ СОДЕРЖИМОГО КАТАЛОГА
-- =========================================================

local function list(path)
  return coroutine.wrap(function()

    local entries = {}

    for entry in fs.list(path) do
      if filter(entry) then
        local fullPath = fs.concat(path, entry)

        table.insert(entries, stat(fullPath))
      end
    end

    -- Сортировка по размеру.
    if opts.S then

      table.sort(entries, function(a, b)
        if a.size == b.size then
          return a.sortName < b.sortName
        end

        return a.size > b.size
      end)

    -- Сортировка по времени изменения.
    elseif opts.t then

      table.sort(entries, function(a, b)
        if a.time == b.time then
          return a.sortName < b.sortName
        end

        return a.time > b.time
      end)

    -- Сортировка по расширению.
    elseif opts.X then

      table.sort(entries, function(a, b)
        if a.extension == b.extension then
          return a.sortName < b.sortName
        end

        return a.extension < b.extension
      end)

    -- Обычная алфавитная сортировка.
    else

      table.sort(entries, function(a, b)
        return a.sortName < b.sortName
      end)

    end

    -- Вывод отсортированных элементов.
    for i = opts.r and #entries or 1,
        opts.r and 1 or #entries,
        opts.r and -1 or 1 do

      coroutine.yield(entries[i])
    end
  end)
end

-- =========================================================
-- РЕКУРСИВНЫЙ ОБХОД ОДНОГО КАТАЛОГА
-- =========================================================

local function digRoot(rootPath)

  coroutine.yield(stat(rootPath), {})

  if not fs.isDirectory(rootPath) then
    return
  end

  local iterStack = {
    peekable(list(rootPath))
  }

  local pathStack = {rootPath}

  local levelStack = {
    not not iterStack[#iterStack]:peek()
  }

  repeat

    local entry = iterStack[#iterStack]()

    if entry then

      levelStack[#levelStack] =
        not not iterStack[#iterStack]:peek()

      local path = fs.concat(
        fs.concat(table.unpack(pathStack)),
        entry.name
      )

      coroutine.yield(entry, levelStack)

      if entry.isDirectory
        and opts.level > #levelStack then

        table.insert(
          iterStack,
          peekable(list(path))
        )

        table.insert(pathStack, entry.name)

        table.insert(
          levelStack,
          not not iterStack[#iterStack]:peek()
        )
      end

    else

      table.remove(iterStack)
      table.remove(pathStack)
      table.remove(levelStack)

    end

  until #iterStack == 0
end

-- =========================================================
-- ОБХОД НЕСКОЛЬКИХ КОРНЕВЫХ КАТАЛОГОВ
-- =========================================================

local function dig(roots)
  return coroutine.wrap(function()

    for _, root in ipairs(roots) do
      digRoot(root)
    end

  end)
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ ЧИСЕЛ
-- =========================================================

local function nod(number)
  return number
    and (tostring(number):gsub("(%.[0-9]+)0+$", "%1"))
    or "0"
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ РАЗМЕРА ФАЙЛА
-- =========================================================

local function formatFSize(size)

  if not opts.h
    and not opts["human-readable"]
    and not opts.si then

    return tostring(size)
  end

  local sizes = {
    "Б", "КБ", "МБ", "ГБ", "ТБ", "ПБ"
  }

  local unit = 1
  local power = opts.si and 1000 or 1024

  while size >= power and unit < #sizes do
    size = size / power
    unit = unit + 1
  end

  return nod(math.floor(size * 10) / 10)
    .. " "
    .. sizes[unit]
end

-- =========================================================
-- ФОРМАТИРОВАНИЕ ДАТЫ
-- =========================================================

local function pad(value)
  value = tostring(value)

  return #value >= 2 and value or "0" .. value
end

local function formatTime(timestamp)

  if type(timestamp) ~= "number"
    or timestamp <= 0
    or timestamp ~= timestamp
    or timestamp == math.huge then

    return ""
  end

  local success, date = pcall(
    os.date,
    "*t",
    timestamp
  )

  if not success or not date then
    return ""
  end

  if opts["full-time"] then

    return string.format(
      "%04d-%s-%s %s:%s:%s ",
      date.year,
      pad(date.month),
      pad(date.day),
      pad(date.hour),
      pad(date.min),
      pad(date.sec)
    )

  end

  local monthNames = {
    "Янв", "Фев", "Мар", "Апр",
    "Май", "Июн", "Июл", "Авг",
    "Сен", "Окт", "Ноя", "Дек"
  }

  return string.format(
    "%s %s %s:%s ",
    monthNames[date.month] or "???",
    pad(date.day),
    pad(date.hour),
    pad(date.min)
  )
end

-- =========================================================
-- ПРОВЕРКА ДОСТУПА К ФАЙЛОВОЙ СИСТЕМЕ
-- =========================================================

local function isReadOnly(entry)

  if not entry.fs then
    return nil
  end

  if type(entry.fs.isReadOnly) ~= "function" then
    return nil
  end

  local success, result = pcall(
    entry.fs.isReadOnly
  )

  if not success then
    return nil
  end

  return result
end

-- =========================================================
-- ВЫВОД ОДНОГО ЭЛЕМЕНТА
-- =========================================================

local function writeEntry(entry, levelStack)

  -- Линии дерева.
  for i, hasNext in ipairs(levelStack) do

    if opts.i then
      break
    end

    if i == #levelStack then

      if hasNext then
        io.write("├── ")
      else
        io.write("└── ")
      end

    else

      if hasNext then
        io.write("│   ")
      else
        io.write("    ")
      end

    end
  end

  -- Подробная информация.
  if opts.l then

    io.write("[")

    local fileType =
      entry.isDirectory and "К"
      or entry.isLink and "С"
      or "Ф"

    local readOnly = isReadOnly(entry)

    local access =
      readOnly == true and "только чтение"
      or readOnly == false and "чтение/запись"
      or "неизвестно"

    io.write(fileType, " | ")
    io.write(access, " | ")

    io.write(formatFSize(entry.size), " | ")

    io.write(formatTime(entry.time))

    io.write("] ")
  end

  -- Кавычки.
  if opts.Q then
    io.write('"')
  end

  -- Цвет имени.
  if opts.color == "always" then
    io.write("\27[", colorize(entry), "m")
  end

  -- Имя или полный путь.
  if opts.f then
    io.write(entry.path)
  else
    io.write(entry.name)
  end

  -- Сброс цвета.
  if opts.color == "always" then
    io.write("\27[0m")
  end

  -- Индикатор каталога.
  if opts.p and entry.isDirectory then
    io.write("/")
  end

  if opts.Q then
    io.write('"')
  end

  io.write("\n")
end

-- =========================================================
-- ИТОГОВАЯ СТАТИСТИКА
-- =========================================================

local function writeCount(dirs, files)

  io.write("\n")

  io.write(
    "Каталогов: ",
    tostring(dirs),
    ", файлов: ",
    tostring(files),
    "\n"
  )
end

-- =========================================================
-- ПОДГОТОВКА КОРНЕВЫХ ПУТЕЙ
-- =========================================================

local roots = {}

for _, arg in ipairs(args) do

  local success, path = pcall(
    shell.resolve,
    arg
  )

  if not success or not path then
    die(
      "не удалось обработать путь: ",
      tostring(arg),
      ": ",
      tostring(path)
    )
  end

  local realSuccess, real, reason = pcall(
    fs.realPath,
    path
  )

  if not realSuccess then
    die(
      "ошибка обработки пути ",
      path,
      ": ",
      tostring(real)
    )
  end

  if not real then
    die(
      "не удалось получить реальный путь ",
      path,
      ": ",
      tostring(reason or "неизвестная ошибка")
    )
  end

  local existsSuccess, exists = pcall(
    fs.exists,
    real
  )

  if not existsSuccess or not exists then
    die(
      "объект не найден или недоступен: ",
      path
    )
  end

  table.insert(roots, real)
end

-- =========================================================
-- ОСНОВНОЙ ОБХОД И ВЫВОД
-- =========================================================

local dirs = 0
local files = 0

for entry, levelStack in dig(roots) do

  -- Подсчёт каталогов и файлов.
  if opts.R or #levelStack > 0 then

    if entry.isDirectory then
      dirs = dirs + 1
    else
      files = files + 1
    end

  end

  -- Вывод элемента.
  writeEntry(entry, levelStack)

  -- Периодическая передача управления.
  yieldopt()
end

-- =========================================================
-- ЗАВЕРШЕНИЕ
-- =========================================================

if not opts.C then
  writeCount(dirs, files)
end

return 0

-- =========================================================
-- КОНЕЦ ПРОГРАММЫ
-- =========================================================
