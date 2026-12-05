
--[[
  OpenOS RU
  Системный загрузчик
  Основа: оригинальная OpenOS
]]

-- ==========================================
-- ЗАГРУЗКА СИСТЕМНОГО ЯДРА
-- ==========================================

do
  local addr = computer.getBootAddress()
  local invoke = component.invoke

  -- Загрузка и компиляция системного файла
  local function loadfile(file)
    local handle, reason = invoke(addr, "open", file)

    if not handle then
      error(
        "Не удалось открыть системный файл: "
        .. file .. "\nПричина: "
        .. tostring(reason or "неизвестная ошибка"),
        0
      )
    end

    local chunks = {}

    -- Чтение файла небольшими блоками
    while true do
      local ok, data, readReason = pcall(
        invoke,
        addr,
        "read",
        handle,
        8192
      )

      if not ok then
        pcall(invoke, addr, "close", handle)
        error("Ошибка чтения файла " .. file .. ": " .. tostring(data), 0)
      end

      if not data then
        if readReason then
          pcall(invoke, addr, "close", handle)
          error("Ошибка чтения файла " .. file .. ": " .. tostring(readReason), 0)
        end

        break
      end

      chunks[#chunks + 1] = data
    end

    -- Закрываем файл после чтения
    local closeOk, closeReason = pcall(
      invoke,
      addr,
      "close",
      handle
    )

    if not closeOk then
      error("Не удалось закрыть файл " .. file .. ": " .. tostring(closeReason), 0)
    end

    -- Компиляция Lua-кода
    local chunk, compileError = load(
      table.concat(chunks),
      "=" .. file,
      "bt",
      _G
    )

    if not chunk then
      error(
        "Ошибка компиляции файла " .. file .. ":\n"
        .. tostring(compileError),
        0
      )
    end

    return chunk
  end

  -- Запуск системного загрузчика
  loadfile("/lib/core/boot.lua")(loadfile)
end

-- ==========================================
-- ГЛАВНЫЙ ЦИКЛ СИСТЕМЫ
-- ==========================================

while true do
  local result, reason = xpcall(function()
    local shell = require("shell").getShell()
    shell()
  end, function(msg)
    return tostring(msg) .. "\n" .. debug.traceback("", 2)
  end)

  if not result then
    -- Вывод системной ошибки
    io.stderr:write(
      tostring(reason or "Неизвестная системная ошибка"),
      "\n"
    )

    io.write("\nНажмите любую клавишу для продолжения...\n")

    -- Небольшая задержка перед ожиданием ввода
    os.sleep(0.5)

    -- Ожидание нажатия клавиши
    require("event").pull("key")
  end
end
