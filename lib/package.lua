
local package = {}

-------------------------------------------------------------------------------
-- Настройки загрузчика
-------------------------------------------------------------------------------

package.config = "/\n;\n?\n!\n-\n"

package.path = table.concat({
  "/lib/?.lua",
  "/usr/lib/?.lua",
  "/home/lib/?.lua",
  "./?.lua",
  "/lib/?/init.lua",
  "/usr/lib/?/init.lua",
  "/home/lib/?/init.lua",
  "./?/init.lua"
}, ";")

-------------------------------------------------------------------------------
-- Внутренние таблицы
-------------------------------------------------------------------------------

local loading = {}
local preload = {}
local searchers = {}

local loaded = {
  ["_G"] = _G,
  ["bit32"] = bit32,
  ["coroutine"] = coroutine,
  ["math"] = math,
  ["os"] = os,
  ["package"] = package,
  ["string"] = string,
  ["table"] = table
}

package.loaded = loaded
package.preload = preload
package.searchers = searchers

-------------------------------------------------------------------------------
-- Вспомогательные функции
-------------------------------------------------------------------------------

-- Экранирование специальных символов Lua-шаблона.
local function escapePattern(value)
  return (value:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"))
end

-------------------------------------------------------------------------------
-- Поиск файлов модулей
-------------------------------------------------------------------------------

function package.searchpath(name, path, sep, rep)
  checkArg(1, name, "string")
  checkArg(2, path, "string")

  sep = sep or "."
  rep = rep or "/"

  -- Заменяем разделители имени модуля на разделители пути.
  -- Например:
  --   example.module -> example/module
  local pattern = escapePattern(sep)

  name = string.gsub(name, pattern, function()
    return rep
  end)

  local fs = require("filesystem")
  local errorFiles = {}

  -- Перебираем все шаблоны путей.
  for subPath in string.gmatch(path, "([^;]+)") do

    -- Заменяем знак вопроса именем модуля.
    -- Функция-замена не интерпретирует символы % в имени.
    subPath = string.gsub(subPath, "%?", function()
      return name
    end)

    -- Относительные пути преобразуем в абсолютные.
    if subPath:sub(1, 1) ~= "/" and os.getenv then
      subPath = fs.concat(
        os.getenv("PWD") or "/",
        subPath
      )
    end

    -- Проверяем существование файла и возможность его открытия.
    if fs.exists(subPath) then
      local file = fs.open(subPath, "r")

      if file then
        file:close()
        return subPath
      end
    end

    table.insert(
      errorFiles,
      "no file '" .. subPath .. "'"
    )
  end

  return nil, table.concat(errorFiles, "\n\t")
end

-------------------------------------------------------------------------------
-- Поисковик предварительно зарегистрированных модулей
-------------------------------------------------------------------------------

table.insert(searchers, function(module)
  if package.preload[module] then
    return package.preload[module]
  end

  return "no field package.preload['" .. module .. "']"
end)

-------------------------------------------------------------------------------
-- Поисковик файловых модулей
-------------------------------------------------------------------------------

table.insert(searchers, function(module)
  local library
  local path
  local status

  path, status = package.searchpath(
    module,
    package.path
  )

  if not path then
    return status
  end

  library, status = loadfile(path)

  if not library then
    error(string.format(
      "error loading module '%s' from file '%s':\n\t%s",
      module,
      path,
      status
    ))
  end

  return library, module
end)

-------------------------------------------------------------------------------
-- Загрузка модулей
-------------------------------------------------------------------------------

function require(module)
  checkArg(1, module, "string")

  -- Возвращаем уже загруженный модуль.
  if loaded[module] ~= nil then
    return loaded[module]
  end

  -- Обнаруживаем циклическую загрузку.
  if loading[module] then
    error(
      "already loading: "
      .. module
      .. "\n"
      .. debug.traceback(),
      2
    )
  end

  local library
  local status
  local arg

  local errors = ""

  -- Проверяем корректность списка поисковиков.
  if type(searchers) ~= "table" then
    error("'package.searchers' must be a table", 2)
  end

  -- Поисковики выполняются строго по порядку.
  for _, searcher in ipairs(searchers) do

    library, arg = searcher(module)

    -- Найден загрузчик модуля.
    if type(library) == "function" then
      break
    end

    -- Добавляем сообщение об ошибке поиска.
    if library ~= nil then
      errors = errors
        .. "\n\t"
        .. tostring(library)
    end

    library = nil
  end

  -- Ни один поисковик не нашёл модуль.
  if not library then
    error(string.format(
      "module '%s' not found:%s",
      module,
      errors
    ), 2)
  end

  -- Отмечаем модуль как загружающийся.
  loading[module] = true

  -- Выполняем загрузчик модуля.
  local success, result = pcall(
    library,
    arg or module
  )

  -- В любом случае снимаем отметку загрузки.
  loading[module] = nil

  -- Обрабатываем ошибку выполнения модуля.
  if not success then
    error(string.format(
      "module '%s' load failed:\n%s",
      module,
      tostring(result)
    ), 2)
  end

  -- Сохраняем результат загрузки.
  --
  -- Если модуль ничего не вернул, считаем его
  -- успешно загруженным и сохраняем true.
  if result == nil then
    result = true
  end

  loaded[module] = result

  return result
end

-------------------------------------------------------------------------------
-- Отложенная загрузка библиотек
-------------------------------------------------------------------------------

function package.delay(lib, file)
  local mt = {}

  -- Функция отложенной загрузки.
  local function loadLibrary(tbl, key)
    -- Отключаем обработчик перед загрузкой файла,
    -- чтобы избежать повторного вызова __index.
    mt.__index = nil

    local success, result = pcall(dofile, file)

    -- Если загрузка завершилась ошибкой,
    -- разрешаем повторную попытку.
    if not success then
      mt.__index = loadLibrary
      error(result, 2)
    end

    -- Возвращаем запрошенное поле библиотеки.
    return tbl[key]
  end

  mt.__index = loadLibrary

  -- Подключаем отложенную загрузку внутренних функций.
  if lib.internal then
    setmetatable(lib.internal, mt)
  end

  -- Подключаем отложенную загрузку основной библиотеки.
  setmetatable(lib, mt)
end

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return package
