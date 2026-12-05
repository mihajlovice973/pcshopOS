
local cmd, arg, options, devices = ...

local function select_prompt(devs, prompt)
  if type(devs) ~= "table" then
    io.stderr:write("Ошибка: список устройств недоступен.\n")
    os.exit(1)
  end

  -- Сортировка устройств по пути.
  table.sort(devs, function(a, b)
    return tostring(a.path or "") < tostring(b.path or "")
  end)

  local num_devs = #devs

  if num_devs == 0 then
    return nil
  end

  -- Если устройство только одно, выбираем его автоматически.
  if num_devs == 1 then
    return devs[1]
  end

  io.write(prompt, "\n\n")

  for i = 1, num_devs do
    local src = devs[i]
    local dev = src.dev

    local properties = src.prop or {}
    local selection_label = properties.label

    if not selection_label and dev.getLabel then
      local success, label = pcall(dev.getLabel)
      if success then
        selection_label = label
      end
    end

    local address = tostring(dev.address or "неизвестно")
    local path = tostring(src.path or "неизвестно")

    if selection_label and selection_label ~= "" then
      selection_label = string.format(
        "%s (%s...)",
        tostring(selection_label),
        address:sub(1, 8)
      )
    else
      selection_label = address
    end

    local read_only = false

    if dev.isReadOnly then
      local success, result = pcall(dev.isReadOnly)
      read_only = success and result or false
    end

    io.write(string.format(
      "%d) %s — %s [%s]\n",
      i,
      selection_label,
      path,
      read_only and "только чтение" or "запись разрешена"
    ))
  end

  io.write("\nВведите номер устройства от 1 до ", num_devs, ".\n")
  io.write("Введите «q», чтобы отменить установку: ")

  -- Максимум пять попыток ввода.
  for attempt = 1, 5 do
    local result = io.read() or "q"
    result = tostring(result):match("^%s*(.-)%s*$")

    if result == "q" or result == "Q" then
      io.write("\nУстановка отменена.\n")
      os.exit(0)
    end

    local number = tonumber(result)

    if number
      and number == math.floor(number)
      and number >= 1
      and number <= num_devs then
      return devs[number]
    end

    if attempt < 5 then
      io.write("Неверный ввод. Попробуйте ещё раз: ")
      os.sleep(0)
    end
  end

  io.stderr:write("\nСлишком много неправильных попыток. Установка отменена.\n")
  os.exit(1)
end

if cmd == "select" then
  if type(options) ~= "table" then
    options = {}
  end

  if type(devices) ~= "table" then
    devices = {}
  end

  if arg == "sources" then
    if #devices == 0 then
      if options.label then
        io.stderr:write(
          "Не найдено устройство с меткой: " ..
          tostring(options.label) .. "\n"
        )
      elseif options.from then
        io.stderr:write(
          "Не найден источник установки: " ..
          tostring(options.from) .. "\n"
        )
      else
        io.stderr:write("Нет доступных источников установки.\n")
      end

      os.exit(1)
    end

    return select_prompt(
      devices,
      "С какого устройства установить pcshopOS?"
    )

  elseif arg == "targets" then
    if #devices == 0 then
      if options.to then
        io.stderr:write(
          "Не найдено целевое устройство: " ..
          tostring(options.to) .. "\n"
        )
      else
        io.stderr:write(
          "Нет доступных устройств для записи. Установка невозможна.\n"
        )
      end

      os.exit(1)
    end

    return select_prompt(
      devices,
      "На какое устройство установить pcshopOS?"
    )
  end
end
