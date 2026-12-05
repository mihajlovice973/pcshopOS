
--[[
  pcshopOS
  Системная библиотека командной оболочки.

  Назначение:
  - Загрузка командных оболочек.
  - Кеширование загруженных оболочек.
  - Управление псевдонимами команд.
  - Управление переменными процесса.
  - Получение и изменение рабочей директории.
  - Поиск исполняемых файлов.
  - Обработка аргументов и параметров команд.

  Возможности:
  - Поддержка переменной PATH.
  - Поддержка переменной SHELL.
  - Поддержка коротких параметров (-a, -b).
  - Поддержка длинных параметров (--help).
  - Поддержка значений параметров (--name=value).
  - Поддержка разделителя параметров (--).
  - Поддержка Unicode в коротких параметрах.
  - Кеширование оболочек с использованием слабых ссылок.

  Совместимость:
  - Minecraft OpenComputers
  - OpenOS
  - Lua 5.2

  Важно:
  Публичный API сохранён для совместимости
  с существующими системными программами.
]]

local fs = require("filesystem")
local unicode = require("unicode")
local process = require("process")

local shell = {}

local string = string
local table = table
local type = type
local pairs = pairs
local ipairs = ipairs
local tostring = tostring

-- =========================================================
-- Кеш командных оболочек
-- =========================================================

-- Используются слабые значения.
--
-- Загруженные оболочки могут автоматически освобождаться
-- сборщиком мусора, если на них больше нет ссылок.
--
-- Оболочки не должны хранить изменяемое глобальное состояние,
-- поскольку один и тот же загруженный файл может вызываться
-- несколькими процессами.

local shells = setmetatable({}, {
  __mode = "v"
})

-- =========================================================
-- Получение командной оболочки
-- =========================================================

-- Определяет оболочку через переменную SHELL.
-- Если переменная не задана, используется /bin/sh.
--
-- Возвращает:
--   function — загруженная оболочка;
--   nil, reason — описание ошибки.

function shell.getShell()
  local shellPath = os.getenv("SHELL") or "/bin/sh"

  local shellName, reason = shell.resolve(shellPath, "lua")

  if not shellName then
    return nil,
      "не удалось найти командную оболочку \""
      .. shellPath .. "\": " .. tostring(reason)
  end

  -- Проверяем кеш.
  local cached = shells[shellName]

  if cached then
    return cached
  end

  -- Загружаем оболочку в отдельное окружение.
  --
  -- Не создаём копию _G целиком:
  -- глобальные функции и библиотеки наследуются
  -- через метатаблицу.

  local environment = setmetatable({}, {
    __index = _G
  })

  local sh, loadReason = loadfile(
    shellName,
    nil,
    environment
  )

  if sh then
    shells[shellName] = sh
  end

  return sh, loadReason
end

-- =========================================================
-- Инициализация данных процесса
-- =========================================================

-- Подготавливает таблицы aliases и vars.
--
-- Если процесс ещё не имеет собственных таблиц,
-- копирует унаследованные значения.
--
-- Это позволяет процессам использовать собственные
-- псевдонимы и переменные, не изменяя данные родителя.

function shell.prime()
  local data = process.info().data

  local keys = {
    "aliases",
    "vars"
  }

  for _, key in ipairs(keys) do
    -- Проверяем наличие собственной таблицы.
    local raw = rawget(data, key)

    if not raw then
      -- Получаем унаследованные данные.
      local current = data[key]

      -- Создаём собственную таблицу процесса.
      local copy = {}

      if current then
        for k, v in pairs(current) do
          copy[k] = v
        end
      end

      data[key] = copy
    end
  end
end

-- =========================================================
-- Работа с псевдонимами команд
-- =========================================================

-- Возвращает значение псевдонима.
--
-- Пример:
-- shell.getAlias("ll")

function shell.getAlias(alias)
  return process.info().data.aliases[alias]
end

-- Создаёт, изменяет или удаляет псевдоним.
--
-- value = nil удаляет псевдоним.
--
-- Пример:
-- shell.setAlias("ll", "ls -l")

function shell.setAlias(alias, value)
  checkArg(1, alias, "string")
  checkArg(2, value, "string", "nil")

  process.info().data.aliases[alias] = value
end

-- =========================================================
-- Текущая рабочая директория
-- =========================================================

-- Возвращает текущую рабочую директорию.
--
-- Если PWD не задана, используется корень файловой системы.

function shell.getWorkingDirectory()
  return os.getenv("PWD") or "/"
end

-- Изменяет текущую рабочую директорию.
--
-- Проверяет существование директории.
-- Удаляет лишний завершающий слеш.
--
-- Возвращает:
--   true — операция выполнена;
--   nil, reason — ошибка.

function shell.setWorkingDirectory(dir)
  checkArg(1, dir, "string")

  -- Нормализуем путь.
  local canonical = fs.canonical(dir)

  canonical = canonical
    :gsub("^$", "/")
    :gsub("(.)/$", "%1")

  -- Проверяем существование директории.
  if fs.isDirectory(canonical) then
    os.setenv("PWD", canonical)
    return true
  end

  return nil, "указанный путь не является директорией"
end

-- =========================================================
-- Определение и поиск файлов
-- =========================================================

-- Преобразует путь в абсолютный или канонический.
--
-- Если ext не указан:
--   возвращает полный путь без проверки существования.
--
-- Если ext указан:
--   выполняет поиск файла в заданном каталоге
--   или в каталогах из PATH.
--
-- Примеры:
-- shell.resolve("/bin/sh")
-- shell.resolve("sh", "lua")
-- shell.resolve("./program", "lua")

function shell.resolve(path, ext)
  checkArg(1, path, "string")

  -- Подготавливаем исходный путь.
  local dir = path

  -- Относительный путь дополняем текущей директорией.
  if dir:find("/", 1, true) ~= 1 then
    dir = fs.concat(
      shell.getWorkingDirectory(),
      dir
    )
  end

  local name = fs.name(path)

  -- Определяем директорию.
  dir = fs[name and "path" or "canonical"](dir)

  local fullname = fs.concat(dir, name or "")

  -- Без расширения возвращаем нормализованный путь.
  if not ext then
    return fullname
  end

  checkArg(2, ext, "string")

  -- Если имя файла отсутствует, искать нечего.
  if not name then
    return nil, "файл не найден"
  end

  -- Если путь содержит слеш, поиск выполняется
  -- непосредственно в указанной директории.
  --
  -- В противном случае используется PATH.

  local searchIn

  if path:find("/", 1, true) then
    searchIn = dir
  else
    searchIn = os.getenv("PATH") or ""
  end

  -- Перебираем директории поиска.
  for searchPath in string.gmatch(searchIn, "[^:]+") do

    -- Приводим относительные директории PATH
    -- к нормализованному виду.
    local searchName = fs.concat(
      shell.resolve(searchPath),
      name
    )

    -- Если файл без расширения отсутствует,
    -- пробуем добавить указанное расширение.
    if not fs.exists(searchName) then
      searchName = searchName .. "." .. ext
    end

    -- Возвращаем только существующий файл,
    -- не являющийся директорией.
    if fs.exists(searchName)
      and not fs.isDirectory(searchName) then

      return searchName
    end
  end

  return nil, "файл не найден"
end

-- =========================================================
-- Разбор аргументов командной строки
-- =========================================================

-- Разделяет аргументы и параметры.
--
-- Поддерживаемые варианты:
--
-- -a
-- -abc
-- --help
-- --name=value
-- --
--
-- Всё после отдельного параметра "--"
-- рассматривается как обычные аргументы.
--
-- Возвращает:
--   args — таблица аргументов;
--   options — таблица параметров.

function shell.parse(...)
  local params = table.pack(...)

  local args = {}
  local options = {}

  local doneWithOptions = false

  for i = 1, params.n do
    local param = params[i]

    if not doneWithOptions and type(param) == "string" then

      -- Завершаем обработку параметров.
      if param == "--" then
        doneWithOptions = true

      -- Длинные параметры: --name или --name=value.
      elseif param:sub(1, 2) == "--" then

        local key, value = param:match(
          "^%-%-(.-)=(.*)$"
        )

        if not key then
          key = param:sub(3)
          value = true
        end

        options[key] = value

      -- Короткие параметры: -a, -abc.
      elseif param:sub(1, 1) == "-"
        and param ~= "-" then

        -- Используем Unicode для корректной
        -- обработки многобайтовых символов.
        local length = unicode.len(param)

        for j = 2, length do
          local option = unicode.sub(param, j, j)

          options[option] = true
        end

      else
        args[#args + 1] = param
      end

    else
      -- Обычный аргумент.
      -- Сюда также попадают все значения после "--".
      args[#args + 1] = param
    end
  end

  return args, options
end

-- =========================================================
-- Дополнительные системные функции
-- =========================================================

-- Подключаем расширения командной оболочки pcshopOS.
--
-- Расширенные функции должны предоставляться
-- файлом /lib/core/full_shell.lua.

require("package").delay(
  shell,
  "/lib/core/full_shell.lua"
)

-- =========================================================
-- Экспорт библиотеки
-- =========================================================

return shell
