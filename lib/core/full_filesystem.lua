
local filesystem = require("filesystem")
local component = require("component")
local shell = require("shell")

-- =========================================================
-- Создание каталогов
-- =========================================================

function filesystem.makeDirectory(path)
  checkArg(1, path, "string")

  if filesystem.exists(path) then
    return nil, "файл или каталог с таким именем уже существует"
  end

  local node, rest = filesystem.findNode(path)

  if not node then
    return nil, "не удалось определить файловую систему"
  end

  if node.fs and rest then
    local success, reason = node.fs.makeDirectory(rest)

    if not success and not reason and node.fs.isReadOnly() then
      reason = "файловая система доступна только для чтения"
    end

    return success, reason
  end

  if node.fs then
    return nil, "виртуальный каталог с таким именем уже существует"
  end

  return nil, "невозможно создать каталог внутри виртуального каталога"
end

-- =========================================================
-- Время последнего изменения
-- =========================================================

function filesystem.lastModified(path)
  checkArg(1, path, "string")

  local node, rest, vnode, vrest =
    filesystem.findNode(path, false, true)

  if not node or not vnode then
    return 0
  end

  if not vnode.fs and not vrest then
    return 0
  end

  if node.fs and rest then
    return node.fs.lastModified(rest) or 0
  end

  return 0
end

-- =========================================================
-- Перечисление точек монтирования
-- =========================================================

function filesystem.mounts()
  local tmp = {}

  for path, node in pairs(filesystem.fstab) do
    if node and node.fs then
      table.insert(tmp, {
        node.fs,
        path
      })
    end
  end

  local index = #tmp

  return function()
    if index <= 0 then
      return nil
    end

    local entry = tmp[index]
    index = index - 1

    return table.unpack(entry)
  end
end

-- =========================================================
-- Создание символической ссылки
-- =========================================================

function filesystem.link(target, linkpath)
  checkArg(1, target, "string")
  checkArg(2, linkpath, "string")

  if filesystem.exists(linkpath) then
    return nil, "файл или каталог уже существует"
  end

  local linkpath_parent = filesystem.path(linkpath)

  if not filesystem.exists(linkpath_parent) then
    return nil, "родительский каталог не существует"
  end

  local linkpath_real, reason =
    filesystem.realPath(linkpath_parent)

  if not linkpath_real then
    return nil, reason
  end

  if not filesystem.isDirectory(linkpath_real) then
    return nil, "указанный путь не является каталогом"
  end

  local _, _, vnode =
    filesystem.findNode(linkpath_real, true)

  if not vnode then
    return nil, "не удалось определить виртуальный каталог"
  end

  if not vnode.links then
    return nil, "невозможно создать ссылку в этом каталоге"
  end

  local name = filesystem.name(linkpath)

  if vnode.links[name] ~= nil or vnode.children[name] ~= nil then
    return nil, "файл или каталог уже существует"
  end

  vnode.links[name] = target

  return true
end

-- =========================================================
-- Отключение файловой системы
-- =========================================================

function filesystem.umount(fsOrPath)
  checkArg(1, fsOrPath, "string", "table")

  local real
  local fs
  local addr

  if type(fsOrPath) == "string" then
    real = filesystem.realPath(fsOrPath)
    addr = fsOrPath
  else
    fs = fsOrPath
  end

  local paths = {}

  for path, node in pairs(filesystem.fstab) do
    if node and node.fs then
      if real == path
        or addr == node.fs.address
        or fs == node.fs
      then
        table.insert(paths, path)
      end
    end
  end

  for _, path in ipairs(paths) do
    local node = filesystem.fstab[path]

    if node then
      filesystem.fstab[path] = nil

      node.fs = nil

      if node.parent and node.parent.children then
        node.parent.children[node.name] = nil
      end
    end
  end

  return #paths > 0
end

-- =========================================================
-- Размер файла
-- =========================================================

function filesystem.size(path)
  checkArg(1, path, "string")

  local node, rest, vnode, vrest =
    filesystem.findNode(path, false, true)

  if not node or not vnode then
    return 0
  end

  if not vnode.fs and (not vrest or vnode.links[vrest]) then
    return 0
  end

  if node.fs and rest then
    return node.fs.size(rest) or 0
  end

  return 0
end

-- =========================================================
-- Проверка символической ссылки
-- =========================================================

function filesystem.isLink(path)
  checkArg(1, path, "string")

  local name = filesystem.name(path)

  local node, rest, vnode, vrest =
    filesystem.findNode(filesystem.path(path), false, true)

  if not node or not vnode then
    return nil, rest
  end

  if not vnode.links then
    return false
  end

  local target = vnode.links[name]

  -- vrest означает, что текущий узел не является
  -- владельцем ссылки из-за точки монтирования.
  --
  -- Исключение: ссылка может находиться непосредственно
  -- в корне точки монтирования.

  if not vrest and target ~= nil then
    return true, target
  end

  return false
end

-- =========================================================
-- Копирование файлов
-- =========================================================

function filesystem.copy(fromPath, toPath)
  checkArg(1, fromPath, "string")
  checkArg(2, toPath, "string")

  local input, reason = filesystem.open(fromPath, "rb")

  if not input then
    return false, reason or "не удалось открыть исходный файл"
  end

  local output
  local success = false

  local function closeInput()
    if input then
      local handle = input
      input = nil
      return handle:close()
    end
    return true
  end

  local function closeOutput()
    if output then
      local handle = output
      output = nil
      return handle:close()
    end
    return true
  end

  output, reason = filesystem.open(toPath, "wb")

  if not output then
    closeInput()
    return false, reason or "не удалось создать файл назначения"
  end

  while true do
    local data, readReason = input:read(1024)

    if data == nil then
      if readReason then
        reason = readReason
      else
        success = true
      end
      break
    end

    local written, writeReason = output:write(data)

    if not written then
      reason = writeReason or "не удалось записать данные"
      success = false
      break
    end
  end

  local outputClosed, outputCloseReason = closeOutput()
  local inputClosed, inputCloseReason = closeInput()

  if not outputClosed then
    success = false
    reason = outputCloseReason or "не удалось закрыть файл назначения"
  end

  if not inputClosed then
    success = false
    reason = inputCloseReason or "не удалось закрыть исходный файл"
  end

  if success then
    return true
  end

  return false, reason or "ошибка копирования файла"
end

-- =========================================================
-- Прокси файловой системы только для чтения
-- =========================================================

local function readonly_wrap(proxy)
  checkArg(1, proxy, "table")

  if proxy.isReadOnly() then
    return proxy
  end

  local function roerr()
    return nil, "файловая система доступна только для чтения"
  end

  return setmetatable({
    rename = roerr,

    open = function(path, mode)
      checkArg(1, path, "string")
      checkArg(2, mode, "string")

      if mode:match("[wa]") then
        return roerr()
      end

      return proxy.open(path, mode)
    end,

    isReadOnly = function()
      return true
    end,

    write = roerr,
    setLabel = roerr,
    makeDirectory = roerr,
    remove = roerr
  }, {
    __index = proxy
  })
end

-- =========================================================
-- Создание прокси для привязанного каталога
-- =========================================================

local function bind_proxy(path)
  local real, reason = filesystem.realPath(path)

  if not real then
    return nil, reason
  end

  if not filesystem.isDirectory(real) then
    return nil, "точка привязки должна быть каталогом"
  end

  local real_fs, real_fs_path = filesystem.get(real)

  if not real_fs then
    return nil, "не удалось определить файловую систему"
  end

  if real == real_fs_path then
    return real_fs
  end

  -- Преобразуем, например, /tmp/foo в относительный путь foo.
  local rest = real:sub(#real_fs_path + 1)

  local function wrap_relative(fp)
    return function(mpath, ...)
      checkArg(1, mpath, "string")
      return fp(filesystem.concat(rest, mpath), ...)
    end
  end

  local bind = {
    type = "filesystem_bind",

    address = real,

    isReadOnly = real_fs.isReadOnly,

    list = wrap_relative(real_fs.list),
    isDirectory = wrap_relative(real_fs.isDirectory),
    size = wrap_relative(real_fs.size),
    lastModified = wrap_relative(real_fs.lastModified),
    exists = wrap_relative(real_fs.exists),
    open = wrap_relative(real_fs.open),
    remove = wrap_relative(real_fs.remove),

    read = real_fs.read,
    write = real_fs.write,
    close = real_fs.close,

    getLabel = function()
      return ""
    end,

    setLabel = function()
      return nil, "невозможно изменить метку точки привязки"
    end
  }

  return bind
end

-- =========================================================
-- Внутренние функции файловой системы
-- =========================================================

filesystem.internal = filesystem.internal or {}

function filesystem.internal.proxy(filter, options)
  checkArg(1, filter, "string")
  checkArg(2, options, "table", "nil")

  options = options or {}

  local address
  local proxy
  local reason

  if options.bind then
    proxy, reason = bind_proxy(filter)
  else
    -- Поиск файловой системы по метке или части адреса.
    for c in component.list("filesystem", true) do
      local label = component.invoke(c, "getLabel")

      if label == filter then
        address = c
        break
      end

      if c:sub(1, #filter) == filter then
        address = c
        break
      end
    end

    if not address then
      return nil, "файловая система не найдена"
    end

    proxy, reason = component.proxy(address)
  end

  if not proxy then
    return nil, reason
  end

  if options.readonly then
    proxy = readonly_wrap(proxy)
  end

  return proxy
end

-- =========================================================
-- Удаление файлов и виртуальных каталогов
-- =========================================================

function filesystem.remove(path)
  checkArg(1, path, "string")

  local function removeVirtual()
    local _, _, vnode, vrest =
      filesystem.findNode(filesystem.path(path), false, true)

    if not vnode then
      return false
    end

    -- vrest указывает на оставшуюся часть пути.
    -- Если он отсутствует, узел находится непосредственно
    -- внутри текущего виртуального каталога.

    if not vrest then
      local name = filesystem.name(path)

      if vnode.children[name] or vnode.links[name] then
        vnode.children[name] = nil
        vnode.links[name] = nil

        -- Удаляем пустые виртуальные каталоги вверх по дереву.
        while vnode
          and vnode.parent
          and not vnode.fs
          and not next(vnode.children)
          and not next(vnode.links)
        do
          vnode.parent.children[vnode.name] = nil
          vnode = vnode.parent
        end

        return true
      end
    end

    return false
  end

  local function removePhysical()
    local node, rest = filesystem.findNode(path)

    if node and node.fs and rest then
      return node.fs.remove(rest)
    end

    return false
  end

  -- Выполняем обе операции, поскольку путь может иметь
  -- одновременно виртуальную и физическую составляющую.
  local success = removeVirtual()

  success = removePhysical() or success

  if success then
    return true
  end

  return nil, "файл или каталог не существует"
end

-- =========================================================
-- Переименование файлов и ссылок
-- =========================================================

function filesystem.rename(oldPath, newPath)
  checkArg(1, oldPath, "string")
  checkArg(2, newPath, "string")

  if filesystem.isLink(oldPath) then
    local _, _, vnode =
      filesystem.findNode(filesystem.path(oldPath))

    if not vnode or not vnode.links then
      return nil, "не удалось определить символическую ссылку"
    end

    local target = vnode.links[filesystem.name(oldPath)]

    if target == nil then
      return nil, "символическая ссылка не существует"
    end

    local result, reason = filesystem.link(target, newPath)

    if result then
      local removed, removeReason = filesystem.remove(oldPath)

      if not removed then
        return nil, removeReason or "не удалось удалить старую ссылку"
      end
    end

    return result, reason
  end

  local oldNode, oldRest = filesystem.findNode(oldPath)
  local newNode, newRest = filesystem.findNode(newPath)

  if oldNode
    and newNode
    and oldNode.fs
    and oldRest
    and newNode.fs
    and newRest
  then
    if oldNode.fs.address == newNode.fs.address then
      return oldNode.fs.rename(oldRest, newRest)
    else
      -- При перемещении между разными файловыми системами
      -- используем копирование с последующим удалением.
      local result, reason = filesystem.copy(oldPath, newPath)

      if result then
        return filesystem.remove(oldPath)
      end

      return nil, reason
    end
  end

  return nil, "невозможно выполнить операцию в виртуальном каталоге"
end

-- =========================================================
-- Настройка автоматического запуска
-- =========================================================

local isAutorunEnabled = nil

local function saveConfig()
  local root = filesystem.get("/")

  if root and not root.isReadOnly() then
    local f = filesystem.open("/etc/filesystem.cfg", "w")

    if f then
      f:write("autorun=" .. tostring(isAutorunEnabled))
      f:close()
    end
  end
end

function filesystem.isAutorunEnabled()
  if isAutorunEnabled == nil then
    local env = {}

    local config = loadfile(
      "/etc/filesystem.cfg",
      nil,
      env
    )

    if config then
      local ok = pcall(config)

      if ok then
        isAutorunEnabled = not not env.autorun
      else
        isAutorunEnabled = true
      end
    else
      isAutorunEnabled = true
    end

    saveConfig()
  end

  return isAutorunEnabled
end

function filesystem.setAutorunEnabled(value)
  checkArg(1, value, "boolean")

  isAutorunEnabled = value

  saveConfig()
end

-- =========================================================
-- Системные функции os
-- =========================================================

-- Подключаем файловые операции к стандартной библиотеке os.
os.remove = filesystem.remove
os.rename = filesystem.rename

-- Выполнение команд оболочки.
os.execute = function(command)
  if not command then
    return type(shell) == "table"
  end

  return shell.execute(command)
end

-- Завершение текущего процесса.
function os.exit(code)
  error({
    reason = "terminated",
    code = code
  }, 0)
end

-- =========================================================
-- Создание временного имени файла
-- =========================================================

function os.tmpname()
  local path = os.getenv("TMPDIR") or "/tmp"

  if filesystem.exists(path) then
    for _ = 1, 10 do
      local name = filesystem.concat(
        path,
        tostring(math.random(1, 0x7FFFFFFF))
      )

      if not filesystem.exists(name) then
        return name
      end
    end
  end

  return nil
end
