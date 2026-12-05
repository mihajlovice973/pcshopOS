
--[[
  pcshopOS — Файловая система
  -----------------------------------------------
  Управление виртуальной файловой системой,
  накопителями, точками монтирования и путями.

  Основные возможности:
    filesystem.canonical()  — нормализация пути;
    filesystem.concat()     — объединение путей;
    filesystem.get()        — получение файловой системы;
    filesystem.realPath()   — разрешение реального пути;
    filesystem.mount()      — подключение файловой системы;
    filesystem.proxy()      — получение прокси накопителя;
    filesystem.exists()     — проверка существования;
    filesystem.isDirectory()— проверка каталога;
    filesystem.list()       — получение содержимого каталога;
    filesystem.open()       — открытие файла.

  Внутренние структуры:
    mtab — дерево точек монтирования;
    fstab — таблица подключённых файловых систем.

  Совместимость:
    OpenComputers / OpenOS / pcshopOS.
]]

local component = require("component")
local unicode = require("unicode")

local filesystem = {}

-------------------------------------------------------------------------------
-- Внутренняя структура файловой системы
-------------------------------------------------------------------------------

-- Корень дерева точек монтирования.
local mtab = {
  name = "",
  children = {},
  links = {}
}

-- Таблица подключённых файловых систем.
-- Ключ — реальный путь точки монтирования.
local fstab = {}

-------------------------------------------------------------------------------
-- Разбиение пути на сегменты
-------------------------------------------------------------------------------

-- Разбивает путь на отдельные компоненты.
--
-- Поддерживаются:
--   /home/user/file.txt
--   home/user/file.txt
--   C:\folder\file.txt
--
-- Обрабатываются специальные сегменты:
--   .  — текущий каталог;
--   .. — родительский каталог.

local function segments(path)
  local parts = {}

  for part in path:gmatch("[^\\/]+") do
    local current, up = part:find("^%.?%.$")

    if current then
      if up == 2 then
        table.remove(parts)
      end
    else
      table.insert(parts, part)
    end
  end

  return parts
end

-------------------------------------------------------------------------------
-- Поиск узла виртуальной файловой системы
-------------------------------------------------------------------------------

-- Находит узел дерева по указанному пути.
--
-- Аргументы:
--   path          — путь;
--   create        — создавать отсутствующие узлы;
--   resolve_links — разрешать символические ссылки.
--
-- Возвращает:
--   node  — файловая система, обслуживающая путь;
--   rest  — остаток пути относительно неё;
--   vnode — найденный виртуальный узел;
--   vrest — остаток пути относительно виртуального узла.
--
-- Функция является внутренней частью механизма монтирования.
-- Её алгоритм намеренно сохранён близким к оригинальному OpenOS.

local function findNode(path, create, resolve_links)
  checkArg(1, path, "string")

  local visited = {}
  local parts = segments(path)
  local ancestry = {}

  local node = mtab
  local index = 1

  while index <= #parts do
    local part = parts[index]

    ancestry[index] = node

    if not node.children[part] then
      local link_path = node.links[part]

      if link_path then
        if not resolve_links and #parts == index then
          break
        end

        -- Защита от циклических символических ссылок.
        if visited[path] then
          return nil, string.format(
            "link cycle detected '%s'",
            path
          )
        end

        -- Сохраняем информацию о предыдущих сегментах,
        -- поскольку относительная ссылка может содержать ../..
        visited[path] = index

        local pst_path = "/" .. table.concat(
          parts,
          "/",
          index + 1
        )

        local pre_path

        if link_path:match("^[^/]") then
          pre_path = table.concat(
            parts,
            "/",
            1,
            index - 1
          ) .. "/"

          local link_parts = segments(link_path)
          local join_parts = segments(pre_path .. link_path)

          local back = (index - 1 + #link_parts) - #join_parts

          index = index - back
          node = ancestry[index]
        else
          pre_path = ""
          index = 1
          node = mtab
        end

        path = pre_path .. link_path .. pst_path
        parts = segments(path)

        -- Пропускаем перемещение по текущему узлу.
        part = nil

      elseif create then
        node.children[part] = {
          name = part,
          parent = node,
          children = {},
          links = {}
        }

      else
        break
      end
    end

    if part then
      node = node.children[part]
      index = index + 1
    end
  end

  local vnode = node
  local vrest = #parts >= index and table.concat(
    parts,
    "/",
    index
  )

  local rest = vrest

  -- Поднимаемся по дереву до ближайшей смонтированной
  -- файловой системы.
  while node and not node.fs do
    rest = rest and filesystem.concat(node.name, rest)
      or node.name

    node = node.parent
  end

  return node, rest, vnode, vrest
end

-------------------------------------------------------------------------------
-- Нормализация пути
-------------------------------------------------------------------------------

-- Удаляет повторяющиеся разделители, "." и "..".
--
-- Абсолютный путь остаётся абсолютным.
-- Относительный путь остаётся относительным.

function filesystem.canonical(path)
  checkArg(1, path, "string")

  local result = table.concat(
    segments(path),
    "/"
  )

  if unicode.sub(path, 1, 1) == "/" then
    return "/" .. result
  else
    return result
  end
end

-------------------------------------------------------------------------------
-- Объединение путей
-------------------------------------------------------------------------------

-- Объединяет несколько частей пути и нормализует результат.

function filesystem.concat(...)
  local set = table.pack(...)

  for index, value in ipairs(set) do
    checkArg(index, value, "string")
  end

  return filesystem.canonical(
    table.concat(set, "/")
  )
end

-------------------------------------------------------------------------------
-- Получение файловой системы и относительного пути
-------------------------------------------------------------------------------

-- Определяет, какая файловая система обслуживает путь.
--
-- Возвращает:
--   proxy — прокси файловой системы;
--   path  — путь внутри этой файловой системы.
--
-- Если файловая система не найдена:
--   nil, "no such file system"

function filesystem.get(path)
  checkArg(1, path, "string")

  local node = findNode(path)

  -- Защита от отсутствующего узла.
  if not node or not node.fs then
    return nil, "no such file system"
  end

  local proxy = node.fs

  path = ""

  while node and node.parent do
    path = filesystem.concat(
      node.name,
      path
    )

    node = node.parent
  end

  path = filesystem.canonical(path)

  if path ~= "/" then
    path = "/" .. path
  end

  return proxy, path
end

-------------------------------------------------------------------------------
-- Получение реального пути
-------------------------------------------------------------------------------

-- Разрешает символические ссылки и возвращает
-- полный путь в виртуальной файловой системе.

function filesystem.realPath(path)
  checkArg(1, path, "string")

  local node, rest = findNode(
    path,
    false,
    true
  )

  if not node then
    return nil, rest
  end

  local parts = {
    rest or nil
  }

  repeat
    table.insert(parts, 1, node.name)
    node = node.parent
  until not node

  return table.concat(parts, "/")
end

-------------------------------------------------------------------------------
-- Подключение файловой системы
-------------------------------------------------------------------------------

-- Монтирует файловую систему в указанную точку.
--
-- Аргументы:
--   fs   — адрес компонента или прокси файловой системы;
--   path — точка монтирования.
--
-- Первая файловая система должна монтироваться в "/".
--
-- Один и тот же компонент можно подключать
-- в нескольких точках монтирования.

function filesystem.mount(fs, path)
  checkArg(1, fs, "string", "table")

  if type(fs) == "string" then
    fs = filesystem.proxy(fs)
  end

  assert(
    type(fs) == "table",
    "bad argument #1 (file system proxy or address expected)"
  )

  checkArg(2, path, "string")

  local real

  if not mtab.fs then
    if path == "/" then
      real = path
    else
      return nil, "rootfs must be mounted first"
    end

  else
    local why

    real, why = filesystem.realPath(path)

    if not real then
      return nil, why
    end

    if filesystem.exists(real)
      and not filesystem.isDirectory(real) then

      return nil, "mount point is not a directory"
    end
  end

  local fsnode

  -- Проверяем, не смонтирован ли уже этот путь.
  if fstab[real] then
    return nil, "another filesystem is already mounted here"
  end

  -- Проверяем, не используется ли этот компонент
  -- в другой точке монтирования.
  for _, node in pairs(fstab) do
    if node.fs.address == fs.address then
      fsnode = node
      break
    end
  end

  if not fsnode then
    fsnode = select(
      3,
      findNode(real, true)
    )

    -- Разрешаем файловой системе перехватывать
    -- операции со своим виртуальным узлом.
    fs.fsnode = fsnode

  else
    -- Создаём дополнительную точку монтирования
    -- для уже используемого компонента.
    local pwd = filesystem.path(real)

    local parent = select(
      3,
      findNode(pwd, true)
    )

    local name = filesystem.name(real)

    fsnode = setmetatable({
      name = name,
      parent = parent
    }, {
      __index = fsnode
    })

    parent.children[name] = fsnode
  end

  fsnode.fs = fs
  fstab[real] = fsnode

  return true
end

-------------------------------------------------------------------------------
-- Получение родительского каталога
-------------------------------------------------------------------------------

-- Возвращает путь к каталогу, содержащему указанный путь.
--
-- Примеры:
--   filesystem.path("/home/user/file.txt") -> "/home/user/"
--   filesystem.path("home/user/file.txt")  -> "home/user/"

function filesystem.path(path)
  checkArg(1, path, "string")

  local parts = segments(path)

  local result = table.concat(
    parts,
    "/",
    1,
    #parts - 1
  ) .. "/"

  if unicode.sub(path, 1, 1) == "/"
    and unicode.sub(result, 1, 1) ~= "/" then

    return "/" .. result
  else
    return result
  end
end

-------------------------------------------------------------------------------
-- Получение имени файла или каталога
-------------------------------------------------------------------------------

-- Возвращает последний сегмент пути.

function filesystem.name(path)
  checkArg(1, path, "string")

  local parts = segments(path)

  return parts[#parts]
end

-------------------------------------------------------------------------------
-- Получение прокси файловой системы
-------------------------------------------------------------------------------

-- Возвращает прокси компонента файловой системы.
--
-- Для простого случая используется component.proxy().
-- Если необходимы дополнительные параметры или компонент
-- не найден напрямую, применяется расширенная реализация.

function filesystem.proxy(filter, options)
  checkArg(1, filter, "string")

  if not component.list("filesystem")[filter]
    or next(options or {}) then

    -- Расширенная реализация загружается отдельно.
    -- Она поддерживает дополнительные параметры прокси.
    return filesystem.internal.proxy(
      filter,
      options
    )
  end

  -- Возвращаем прямой прокси компонента,
  -- если он подходит для использования.
  return component.proxy(filter)
end

-------------------------------------------------------------------------------
-- Проверка существования объекта
-------------------------------------------------------------------------------

-- Проверяет наличие файла, каталога,
-- точки монтирования или символической ссылки.

function filesystem.exists(path)
  checkArg(1, path, "string")

  if not filesystem.realPath(
    filesystem.path(path)
  ) then
    return false
  end

  local node, rest, vnode, vrest = findNode(path)

  if not vrest or vnode.links[vrest] then
    -- Виртуальный каталог или символическая ссылка.
    return true

  elseif node and node.fs then
    return node.fs.exists(rest)
  end

  return false
end

-------------------------------------------------------------------------------
-- Проверка каталога
-------------------------------------------------------------------------------

-- Возвращает:
--   true       — если объект является каталогом;
--   false      — если объект не является каталогом;
--   nil, error — если путь не удалось разрешить.

function filesystem.isDirectory(path)
  checkArg(1, path, "string")

  local real, reason = filesystem.realPath(path)

  if not real then
    return nil, reason
  end

  local node, rest, vnode, vrest = findNode(real)

  if not vnode.fs and not vrest then
    -- Виртуальный каталог (точка монтирования).
    return true
  end

  if node and node.fs then
    return not rest or node.fs.isDirectory(rest)
  end

  return false
end

-------------------------------------------------------------------------------
-- Получение содержимого каталога
-------------------------------------------------------------------------------

-- Возвращает итератор для перебора содержимого каталога.
--
-- Пример:
--   for name in filesystem.list("/home") do
--     print(name)
--   end
--
-- Каталоги обозначаются завершающим символом "/".

function filesystem.list(path)
  checkArg(1, path, "string")

  local node, rest, vnode, vrest = findNode(
    path,
    false,
    true
  )

  local result = {}

  if node then
    result = node.fs
      and node.fs.list(rest or "")
      or {}

    -- Если vrest отсутствует, vnode представляет
    -- конечный каталог указанного пути.
    --
    -- Добавляем дочерние виртуальные каталоги.
    if not vrest then
      for key, child in pairs(vnode.children) do
        if not child.fs
          or fstab[filesystem.concat(path, key)] then

          table.insert(result, key .. "/")
        end
      end

      -- Добавляем символические ссылки.
      for key in pairs(vnode.links) do
        table.insert(result, key)
      end
    end
  end

  -- Убираем повторяющиеся имена.
  local set = {}

  for _, name in ipairs(result) do
    set[filesystem.canonical(name)] = name
  end

  -- Итератор удаляет возвращённые элементы.
  return function()
    local key, value = next(set)

    set[key or false] = nil

    return value
  end
end

-------------------------------------------------------------------------------
-- Открытие файла
-------------------------------------------------------------------------------

-- Открывает файл и возвращает обёртку над файловым дескриптором.
--
-- Поддерживаемые режимы:
--   r  — чтение;
--   rb — чтение в бинарном режиме;
--   w  — запись;
--   wb — запись в бинарном режиме;
--   a  — добавление данных;
--   ab — добавление данных в бинарном режиме.
--
-- Обёртка автоматически направляет вызовы методов
-- в соответствующую файловую систему.

function filesystem.open(path, mode)
  checkArg(1, path, "string")

  mode = tostring(mode or "r")

  checkArg(2, mode, "string")

  assert(
    ({
      r = true,
      rb = true,
      w = true,
      wb = true,
      a = true,
      ab = true
    })[mode],

    "bad argument #2 (r[b], w[b] or a[b] expected, got "
      .. mode
      .. ")"
  )

  local node, rest = findNode(
    path,
    false,
    true
  )

  if not node then
    return nil, rest
  end

  if not node.fs
    or not rest
    or (
      ({r = true, rb = true})[mode]
      and not node.fs.exists(rest)
    ) then

    return nil, "file not found"
  end

  local handle, reason = node.fs.open(
    rest,
    mode
  )

  if not handle then
    return nil, reason
  end

  return setmetatable({
    fs = node.fs,
    handle = handle
  }, {
    __index = function(tbl, key)
      if not tbl.fs[key] then
        return
      end

      if not tbl.handle then
        return nil, "file is closed"
      end

      return function(self, ...)
        local h = self.handle

        if key == "close" then
          self.handle = nil
        end

        return self.fs[key](h, ...)
      end
    end
  })
end

-------------------------------------------------------------------------------
-- Внутренние интерфейсы
-------------------------------------------------------------------------------

-- Эти поля используются другими системными библиотеками.
-- Не удалять и не переименовывать без проверки зависимостей.

filesystem.findNode = findNode
filesystem.segments = segments
filesystem.fstab = fstab

-------------------------------------------------------------------------------
-- Экспорт библиотеки
-------------------------------------------------------------------------------

return filesystem
