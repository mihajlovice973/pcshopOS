
--[[
  pcshopOS — DevFS (Device File System)
  -------------------------------------
  Виртуальная файловая система устройств.

  DevFS предоставляет системным программам доступ
  к устройствам и виртуальным файлам через /dev.

  Основные функции:
    api.create()          — создание виртуального устройства;
    api.register()        — регистрация системных устройств;
    api.getDevice()       — получение устройства по пути;
    api.getDeviceLabel()  — получение имени устройства;
    api.setDeviceLabel()  — изменение имени устройства.

  Функции файловой системы:
    api.proxy.list()
    api.proxy.open()
    api.proxy.read()
    api.proxy.write()
    api.proxy.close()
    api.proxy.seek()
    api.proxy.exists()
    api.proxy.size()
    api.proxy.isDirectory()

  Зависимости:
    filesystem
    text
    device_labeling

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local fs = require("filesystem")
local text = require("text")

local api = {}

-------------------------------------------------------------------------------
-- Создание виртуального узла
-------------------------------------------------------------------------------

-- Создаёт узел DevFS.
--
-- proxy — таблица методов виртуального устройства.
--
-- Если устройство не предоставляет list(),
-- узел может содержать дочерние элементы.

local function new_node(proxy)
  local node = {
    proxy = proxy
  }

  if not proxy or not proxy.list then
    node.children = {}
  end

  return node
end

-------------------------------------------------------------------------------
-- Преобразование массива в строку
-------------------------------------------------------------------------------

-- Объединяет значения массива в строку.
--
-- Все элементы преобразуются через tostring().
--
-- Пример:
--   array_read({"Процессор", "Память"}, ", ")
--
-- Результат:
--   "Процессор, Память"

local function array_read(array, separator)
  separator = separator or " "

  local builder = {}

  for _, value in ipairs(array) do
    table.insert(builder, tostring(value))
  end

  return table.concat(builder, separator)
end

-------------------------------------------------------------------------------
-- Перебор дочерних узлов
-------------------------------------------------------------------------------

-- Возвращает итератор доступных дочерних элементов.
--
-- Узел может:
--   1. Предоставлять собственную функцию list();
--   2. Содержать таблицу children;
--   3. Быть файлом без дочерних элементов.
--
-- Элементы, для которых isAvailable() возвращает false,
-- не включаются в результат.

local function child_iterator(node)
  -- Узел не может одновременно предоставлять list()
  -- и содержать обычное дерево дочерних элементов.
  --
  -- Файл может иметь proxy, но не иметь children.

  local listed = {}

  if node then
    if node.proxy and node.proxy.list then

      -- list должен возвращать таблицу,
      -- а не итератор.
      --
      -- Допускается как таблица, так и функция,
      -- возвращающая таблицу.

      local list = node.proxy.list

      listed = type(list) == "table"
        and list
        or list()

    elseif node.children then
      listed = node.children
    end
  end

  local available = {}

  for name, item in pairs(listed) do
    if type(name) == "string" and #name > 0 then

      -- Обычный прокси оборачивается виртуальным узлом.
      if not item.proxy then
        item = new_node(item)
      end

      -- Проверяем доступность устройства.
      if not item.proxy.isAvailable
        or item.proxy.isAvailable() then

        available[name] = item
      end
    end
  end

  return pairs(available)
end

-------------------------------------------------------------------------------
-- Получение дочернего узла
-------------------------------------------------------------------------------

-- Ищет дочерний элемент по имени.

local function get_child(node, name)
  for child_name, child in child_iterator(node) do
    if child_name == name then
      return child
    end
  end
end

-------------------------------------------------------------------------------
-- Добавление дочернего узла
-------------------------------------------------------------------------------

-- Добавляет новый элемент в виртуальное дерево.
--
-- Нельзя добавлять дочерние узлы непосредственно
-- в прокси, который самостоятельно предоставляет list().

local function add_child(node, name, proxy)
  if not node or (node.proxy and node.proxy.list) then
    return nil, "cannot add child to listing proxy"
  end

  local child = new_node(proxy)

  node.children[name] = child

  return child
end

-------------------------------------------------------------------------------
-- Поиск узла DevFS
-------------------------------------------------------------------------------

-- Находит виртуальный узел по пути.
--
-- Аргументы:
--   path   — путь относительно корня DevFS;
--   create — разрешить создание отсутствующих узлов.
--
-- Возвращает:
--   node       — найденный узел;
--   nil, error — если узел не найден.

local function findNode(path, bCreate)
  checkArg(1, path, "string")
  checkArg(2, bCreate, "boolean", "nil")

  local pathSegments = fs.segments(path)
  local node = api.root

  while #pathSegments > 0 do
    local name = table.remove(pathSegments, 1)

    local nextNode = get_child(node, name)

    if not nextNode then
      if bCreate then
        local created, reason = add_child(node, name)

        if not created then
          return nil, reason or "cannot create child node"
        end
      else
        return nil, "no such file or directory"
      end
    end

    -- Повторный поиск нужен, поскольку add_child()
    -- создаёт узел непосредственно в дереве children.
    node = nextNode or get_child(node, name)
  end

  return node
end

-------------------------------------------------------------------------------
-- Корневой узел DevFS
-------------------------------------------------------------------------------

api.root = new_node()

-------------------------------------------------------------------------------
-- Создание виртуального устройства
-------------------------------------------------------------------------------

-- Создаёт новый файл или каталог DevFS.
--
-- Аргументы:
--   path  — путь устройства;
--   proxy — таблица методов устройства или nil.
--
-- Пример:
--   api.create("devices/example", {
--     read = function()
--       return "Тестовое устройство"
--     end
--   })

function api.create(path, proxy)
  checkArg(1, path, "string")
  checkArg(2, proxy, "table", "nil")

  if path == "" then
    return nil, "invalid devfs path"
  end

  local pwd = fs.path(path)
  local name = fs.name(path)

  if not name or name == "" then
    return nil, "invalid devfs path"
  end

  local pnode, reason = findNode(pwd, true)

  if not pnode then
    return nil, reason
  end

  if get_child(pnode, name) then
    return nil, "file or directory exists"
  end

  return add_child(pnode, name, proxy)
end

-------------------------------------------------------------------------------
-- Прокси файловой системы
-------------------------------------------------------------------------------

-- Интерфейс DevFS для системной файловой подсистемы.

api.proxy = {}

-------------------------------------------------------------------------------
-- Динамическое получение содержимого каталогов
-------------------------------------------------------------------------------

-- Функция inject_dynamic_pairs объявляется заранее,
-- поскольку используется внутри dynamic_list.

local inject_dynamic_pairs

-- Получает содержимое виртуального каталога.
--
-- Возвращает три таблицы:
--   nodes — обычные узлы;
--   links — символические ссылки;
--   dirs  — динамические каталоги.

local function dynamic_list(path, fsnode)
  local nodes = {}
  local links = {}
  local dirs = {}

  local node = findNode(path)

  if node then
    for name, childNode in child_iterator(node) do

      if childNode.proxy and childNode.proxy.link then

        -- Символическая ссылка.
        links[name] = childNode.proxy.link

      elseif childNode.proxy and childNode.proxy.list then

        -- Динамический каталог.
        local child = {
          name = name,
          parent = fsnode
        }

        local childPath = path .. "/" .. name

        inject_dynamic_pairs(
          child,
          childPath,
          true
        )

        dirs[name] = child

      else
        -- Обычный файл или виртуальный узел.
        nodes[name] = childNode
      end
    end
  end

  return nodes, links, dirs
end

-------------------------------------------------------------------------------
-- Динамические children и links
-------------------------------------------------------------------------------

-- Подключает динамическое получение дочерних элементов
-- к узлу виртуальной файловой системы.
--
-- Это позволяет DevFS обновлять содержимое каталогов
-- без постоянного хранения всех дочерних узлов в памяти.

inject_dynamic_pairs = function(fsnode, path, bStoreUse)
  if getmetatable(fsnode) then
    return
  end

  fsnode.children = nil
  fsnode.links = nil

  setmetatable(fsnode, {

    __index = function(tbl, key)
      local bLinks = key == "links"
      local bChildren = key == "children"

      if not bLinks and not bChildren then
        return nil
      end

      local _, links, dirs = dynamic_list(path, tbl)

      if bStoreUse then
        tbl.children = dirs
        tbl.links = links
      end

      return bLinks and links or dirs
    end
  })
end

-------------------------------------------------------------------------------
-- Имена системных устройств
-------------------------------------------------------------------------------

-- Загружаем правила именования устройств.

local label_lib = dofile(
  "/lib/core/device_labeling.lua"
)

label_lib.loadRules()

api.getDeviceLabel = label_lib.getDeviceLabel
api.setDeviceLabel = label_lib.setDeviceLabel

-------------------------------------------------------------------------------
-- Регистрация системных устройств
-------------------------------------------------------------------------------

local registered = false

-- Загружает все описания устройств из каталога:
--   /lib/core/devfs/
--
-- Каждый Lua-файл должен возвращать таблицу,
-- содержащую имена устройств и их прокси.

function api.register(public_proxy)
  if registered then
    return
  end

  checkArg(1, public_proxy, "table")

  local startPath = "/lib/core/devfs/"

  -- Загружаем описания системных устройств.
  for starter in fs.list(startPath) do
    local fullPath = startPath .. starter

    local _, matched = starter:gsub("%.lua$", "")

    if matched > 0 then
      local data = dofile(fullPath)

      if type(data) ~= "table" then
        error(
          "Файл устройства должен возвращать таблицу: "
            .. fullPath,
          2
        )
      end

      for name, entry in pairs(data) do
        api.create(name, entry)
      end
    end
  end

  -- Подключаем динамические каталоги к файловой системе.
  if rawget(public_proxy, "fsnode") then
    inject_dynamic_pairs(
      public_proxy.fsnode,
      ""
    )
  end

  -- Отмечаем регистрацию только после успешной загрузки.
  registered = true
end

-------------------------------------------------------------------------------
-- Список файлов и каталогов
-------------------------------------------------------------------------------

-- Возвращает массив имён элементов каталога.
--
-- Используется системной файловой подсистемой.

function api.proxy.list(path)
  checkArg(1, path, "string")

  local result = {}

  for name in pairs(dynamic_list(path, false)) do
    table.insert(result, name)
  end

  return result
end

-------------------------------------------------------------------------------
-- Проверка каталога
-------------------------------------------------------------------------------

-- Возвращает true, если указанный путь является каталогом.

function api.proxy.isDirectory(path)
  checkArg(1, path, "string")

  local node = findNode(path)

  return node and node.proxy and node.proxy.list
end

-------------------------------------------------------------------------------
-- Получение размера
-------------------------------------------------------------------------------

-- Возвращает размер виртуального файла.
--
-- Для каталогов возвращается 0.
-- Для устройств с size() используется их собственная функция.
-- Для устройств с read() размер определяется по возвращаемой строке.
-- Для массивов размер определяется по объединённому содержимому.

function api.proxy.size(path)
  checkArg(1, path, "string")

  local node = findNode(path)

  if not node or not node.proxy then
    return 0
  end

  local proxy = node.proxy

  if proxy.list then
    return 0
  end

  if proxy.size then
    return proxy.size()
  end

  if proxy.open then
    return 0
  end

  if proxy.read then
    local result = proxy.read()

    if type(result) == "string" then
      return #result
    end

    return 0
  end

  if proxy[1] ~= nil then
    return #array_read(proxy)
  end

  return 0
end

-------------------------------------------------------------------------------
-- Время последнего изменения
-------------------------------------------------------------------------------

-- DevFS не хранит время изменения виртуальных файлов.
-- Поэтому возвращается 0.

function api.proxy.lastModified()
  return 0
end

-------------------------------------------------------------------------------
-- Проверка существования
-------------------------------------------------------------------------------

-- Проверяет наличие виртуального файла или каталога.

function api.proxy.exists(path)
  checkArg(1, path, "string")

  return not not findNode(path)
end

-------------------------------------------------------------------------------
-- Получение устройства по пути
-------------------------------------------------------------------------------

-- Возвращает устройство или файловую систему,
-- соответствующую указанному пути.
--
-- Для /dev используется специальный поиск по дереву DevFS.
-- Для остальных путей возвращается файловая система,
-- обслуживающая соответствующий путь.

function api.getDevice(path)
  checkArg(1, path, "string")

  local device
  local reason = "no such device"

  local real, why = fs.realPath(
    require("shell").resolve(path)
  )

  if not real then
    return nil, why
  end

  if fs.exists(real) then

    -- Определяем полный путь.
    -- Это необходимо из-за особенностей точек монтирования.
    real = fs.path(real) .. (fs.name(real) or "")

    local part, subbed = real:gsub(
      "^/dev/",
      ""
    )

    if subbed > 0 and #part > 0 then

      -- Ищем специальное устройство DevFS.
      local node = findNode(part)

      if node and node.proxy then
        device = node.proxy.device
      end

      if not device then
        reason = "not a device"
      end

    else
      -- Для обычных путей возвращаем файловую систему.
      device, reason = fs.get(real)
    end
  end

  return device, reason
end

-------------------------------------------------------------------------------
-- Открытие виртуального файла
-------------------------------------------------------------------------------

-- Открывает виртуальный файл или устройство.
--
-- Поддерживаются режимы:
--   r — чтение;
--   w — запись;
--   a — добавление;
--
-- Допускаются также дополнительные символы режима,
-- если они поддерживаются внутренней библиотекой text.

function api.proxy.open(path, mode)
  checkArg(1, path, "string")
  checkArg(2, mode, "string", "nil")

  mode = mode or "r"

  local bRead = mode:match("[ra]") ~= nil
  local bWrite = mode:match("[wa]") ~= nil

  if not bRead and not bWrite then
    return nil, "invalid mode"
  end

  ---------------------------------------------------------------------------
  -- Поиск виртуального узла
  ---------------------------------------------------------------------------

  local node, reason = findNode(path)

  if not node then
    return nil, reason
  end

  if not node.proxy or node.proxy.list then
    return nil, "is a directory"
  end

  local proxy = node.proxy

  ---------------------------------------------------------------------------
  -- Обработка символических ссылок
  ---------------------------------------------------------------------------

  -- Если пытаются открыть ссылку напрямую,
  -- передаём операцию обычной файловой системе.
  --
  -- Это необходимо из-за оптимизации хранения узлов DevFS.

  if proxy.link then
    return fs.open(
      "/dev/" .. path,
      mode
    )
  end

  ---------------------------------------------------------------------------
  -- Поддержка простых массивов только для чтения
  ---------------------------------------------------------------------------

  if proxy[1] ~= nil then
    local array = proxy

    proxy.read = function()
      return array_read(array)
    end
  end

  ---------------------------------------------------------------------------
  -- Собственный метод открытия устройства
  ---------------------------------------------------------------------------

  if proxy.open then
    return proxy.open(mode)
  end

  ---------------------------------------------------------------------------
  -- Проверка доступных операций
  ---------------------------------------------------------------------------

  if bRead and not proxy.read then
    return nil, "cannot open for read"
  end

  if bWrite and not proxy.write then
    return nil, "cannot open for write"
  end

  ---------------------------------------------------------------------------
  -- Создание текстового потока
  ---------------------------------------------------------------------------

  local txtRead = bRead and proxy.read()

  if bWrite then
    return text.internal.writer(
      proxy.write,
      mode,
      txtRead
    )
  end

  return text.internal.reader(
    txtRead,
    mode
  )
end

-------------------------------------------------------------------------------
-- Безопасный вызов метода файлового дескриптора
-------------------------------------------------------------------------------

-- Вызывает метод файлового объекта.
--
-- Поддерживаются:
--   обычные функции;
--   таблицы с метаметодом __call.
--
-- Это позволяет использовать разные реализации
-- файловых дескрипторов в DevFS.

local function checked_invoke(handle, method, ...)
  checkArg(1, handle, "table")
  checkArg(2, method, "string")

  local m = handle[method]

  checkArg(3, m, "function", "table", "nil")

  if not m then
    return nil, "bad file handle"
  end

  if type(m) == "table" then
    local mm = getmetatable(m)

    assert(
      mm and mm.__call,
      string.format(
        "FILE handle [%s] method defined, but is not callable",
        tostring(method)
      )
    )
  end

  return m(handle, ...)
end

-------------------------------------------------------------------------------
-- Чтение из файлового дескриптора
-------------------------------------------------------------------------------

function api.proxy.read(handle, ...)
  return checked_invoke(
    handle,
    "read",
    ...
  )
end

-------------------------------------------------------------------------------
-- Закрытие файлового дескриптора
-------------------------------------------------------------------------------

function api.proxy.close(handle, ...)
  return checked_invoke(
    handle,
    "close",
    ...
  )
end

-------------------------------------------------------------------------------
-- Запись в файловый дескриптор
-------------------------------------------------------------------------------

function api.proxy.write(handle, ...)
  return checked_invoke(
    handle,
    "write",
    ...
  )
end

-------------------------------------------------------------------------------
-- Перемещение по файловому дескриптору
-------------------------------------------------------------------------------

function api.proxy.seek(handle, ...)
  return checked_invoke(
    handle,
    "seek",
    ...
  )
end

-------------------------------------------------------------------------------
-- Запрет удаления устройств
-------------------------------------------------------------------------------

function api.proxy.remove()
  return nil, "cannot remove file or directory"
end

-------------------------------------------------------------------------------
-- Запрет создания каталогов через файловый интерфейс
-------------------------------------------------------------------------------

-- Новые элементы DevFS должны создаваться
-- через api.create().

function api.proxy.makeDirectory()
  return nil, "use create in the devfs api"
end

-------------------------------------------------------------------------------
-- Запрет изменения метки DevFS
-------------------------------------------------------------------------------

function api.proxy.setLabel()
  return nil, "cannot set label on devfs"
end

-------------------------------------------------------------------------------
-- Экспорт API
-------------------------------------------------------------------------------

return api
