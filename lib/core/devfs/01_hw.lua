
-- =========================================================
-- pcshopOS: DEVFS — АДАПТЕРЫ УСТРОЙСТВ
-- =========================================================
-- Создаёт виртуальное представление оборудования:
--
-- components/by-type/
--   Устройства, сгруппированные по типам.
--
-- components/by-label/
--   Устройства, сгруппированные по пользовательским меткам.
--
-- components/by-address/
--   Устройства, сгруппированные по адресам.
--
-- Адаптеры устройств находятся в:
-- /lib/core/devfs/adapters/
-- =========================================================

local comp = require("component")
local text = require("text")

-- Кэш загруженных адаптеров.
local dcache = {}

-- Кэш прокси компонентов.
local pcache = {}

-- Каталог адаптеров устройств.
local adapter_pwd = "/lib/core/devfs/adapters/"

local adapter_api = {}

-- =========================================================
-- ПРЕОБРАЗОВАНИЕ АРГУМЕНТОВ
-- =========================================================

-- Преобразует строку аргументов в таблицу значений
-- с учётом типов, указанных в описании адаптера.
--
-- pack[1]     = минимальное количество аргументов.
-- pack[2..n]  = ожидаемые типы аргументов.
--
-- Поддерживаемые типы:
-- boolean
-- number
-- string (по умолчанию)
function adapter_api.toArgsPack(input, pack)
  local split = text.split(input, {"%s"}, true)

  local required = pack[1]
  local num = #split

  if num < required then
    return nil, "Недостаточно аргументов"
  end

  local result = {n = num}

  for index = 1, num do
    local typename = pack[index + 1]
    local token = split[index]

    if typename == "boolean" then
      if token ~= "true" and token ~= "false" then
        return nil, "Некорректное логическое значение"
      end

      token = token == "true"

    elseif typename == "number" then
      token = tonumber(token)

      if not token then
        return nil, "Некорректное числовое значение"
      end
    end

    result[index] = token
  end

  return result
end

-- =========================================================
-- СОЗДАНИЕ ОБРАБОТЧИКА ЗАПИСИ
-- =========================================================

-- Создаёт функцию, которая преобразует входную строку
-- в аргументы и передаёт их указанной функции.
function adapter_api.createWriter(callback, ...)
  local types = table.pack(...)

  return function(input)
    local args, why = adapter_api.toArgsPack(input, types)

    if not args then
      return why
    end

    return callback(
      table.unpack(args, 1, args.n)
    )
  end
end

-- =========================================================
-- СОЗДАНИЕ ПЕРЕКЛЮЧАТЕЛЯ
-- =========================================================

-- Создаёт интерфейс чтения и записи логического состояния.
--
-- read   - функция получения состояния.
-- write  - функция установки состояния.
-- switch - функция переключения состояния.
function adapter_api.create_toggle(read, write, switch)
  return
  {
    -- Чтение состояния.
    read = read and function()
      return tostring(read())
    end,

    -- Запись нового состояния.
    write = write and function(value)
      value = text.trim(tostring(value))

      local on = value == "1" or value == "true"
      local off = value == "0" or value == "false"

      if not on and not off then
        return nil, "Некорректное значение"
      end

      if switch then
        -- При выключении используем отдельную функцию.
        -- При включении вызываем обычную функцию записи.
        (off and switch or write)()
      else
        write(on)
      end
    end
  }
end

-- =========================================================
-- СОЗДАНИЕ ССЫЛОК
-- =========================================================

-- Добавляет уникальную ссылку в таблицу каталога.
--
-- list       - таблица каталога.
-- addr       - адрес назначения ссылки.
-- prefix     - префикс имени.
-- bOmitZero  - если true, первая ссылка без суффикса 0.
function adapter_api.make_link(list, addr, prefix, bOmitZero)
  prefix = prefix or ""

  local zero = bOmitZero and "" or "0"
  local id = 0
  local name

  repeat
    name = string.format(
      "%s%s",
      prefix,
      id == 0 and zero or tostring(id)
    )

    id = id + 1
  until not list[name]

  list[name] =
  {
    link = addr
  }
end

-- =========================================================
-- ВИРТУАЛЬНАЯ ФАЙЛОВАЯ СИСТЕМА КОМПОНЕНТОВ
-- =========================================================

return
{
  components =
  {
    list = function()
      local dirs = {}
      local types = {}
      local labels = {}
      local ads = {}

      -- Каталоги виртуальной файловой системы.
      dirs["by-type"] =
      {
        list = function()
          return types
        end
      }

      dirs["by-label"] =
      {
        list = function()
          return labels
        end
      }

      dirs["by-address"] =
      {
        list = function()
          return ads
        end
      }

      -- ===================================================
      -- ПОЛУЧЕНИЕ И СОРТИРОВКА КОМПОНЕНТОВ
      -- ===================================================

      local hw_addresses = {}

      for addr, componentType in comp.list() do
        hw_addresses[#hw_addresses + 1] =
        {
          type = componentType,
          address = addr,
          primary = comp.isPrimary(addr)
        }
      end

      -- Первичные устройства располагаются первыми.
      -- Внутри групп устройства сортируются по адресу.
      table.sort(hw_addresses, function(a, b)
        if a.primary ~= b.primary then
          return a.primary
        end

        return a.address < b.address
      end)

      -- ===================================================
      -- ПОСТРОЕНИЕ ВИРТУАЛЬНЫХ КАТАЛОГОВ
      -- ===================================================

      for _, device in ipairs(hw_addresses) do
        local componentType = device.type
        local addr = device.address

        -- -----------------------------------------------
        -- ЗАГРУЗКА АДАПТЕРА
        -- -----------------------------------------------

        if not dcache[componentType] then
          local adapter_file =
            adapter_pwd .. componentType .. ".lua"

          local loader = loadfile(
            adapter_file,
            "bt",
            _G
          )

          dcache[componentType] =
            loader and loader(adapter_api)
        end

        local adapter = dcache[componentType]

        if adapter then
          -- ---------------------------------------------
          -- ПОЛУЧЕНИЕ ПРОКСИ УСТРОЙСТВА
          -- ---------------------------------------------

          local proxy = pcache[addr] or comp.proxy(addr)

          pcache[addr] = proxy

          -- ---------------------------------------------
          -- КАТАЛОГ ПО АДРЕСУ
          -- ---------------------------------------------

          ads[addr] =
          {
            list = function()
              local devfs_proxy = adapter(proxy)

              devfs_proxy.address = {proxy.address}
              devfs_proxy.slot = {proxy.slot}
              devfs_proxy.type = {proxy.type}

              devfs_proxy.device =
              {
                device = proxy
              }

              return devfs_proxy
            end
          }

          -- ---------------------------------------------
          -- КАТАЛОГ ПО ТИПУ
          -- ---------------------------------------------

          local type_dir = types[componentType] or
          {
            list = {}
          }

          adapter_api.make_link(
            type_dir.list,
            "../../by-address/" .. addr
          )

          types[componentType] = type_dir

          -- ---------------------------------------------
          -- КАТАЛОГ ПО МЕТКЕ
          -- ---------------------------------------------

          local label = require("devfs").getDeviceLabel(proxy)

          if label then
            adapter_api.make_link(
              labels,
              "../by-address/" .. addr,
              label,
              true
            )
          end
        end
      end

      return dirs
    end
  }
}
