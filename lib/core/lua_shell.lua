
local package = require("package")
local term = require("term")

local function optrequire(...)
  local success, module = pcall(require, ...)
  if success then
    return module
  end
  return nil
end

-- Окружение интерпретатора.
local env

env = setmetatable({}, {
  __index = function(_, key)
    local value = _ENV[key]

    -- Если глобальная переменная отсутствует,
    -- пробуем автоматически подключить библиотеку.
    if value == nil then
      value = optrequire(key)

      if value ~= nil then
        _ENV[key] = value
      end
    end

    return value
  end,

  __pairs = function(t)
    return function(_, key)
      local k, v = next(t, key)

      if not k and t == env then
        t = _ENV
        k, v = next(t)
      end

      if not k and t == _ENV then
        t = package.loaded
        k, v = next(t)
      end

      return k, v
    end
  end,
})

-- Приглашение интерпретатора.
env._PROMPT = tostring(
  env._PROMPT or "\27[32mpcshopOS lua> \27[37m"
)

-- Безопасное получение таблицы по пути:
-- например, math или package.loaded.
local function findTable(t, path, visited)
  if type(t) ~= "table" then
    return nil
  end

  if not path or #path == 0 then
    return t
  end

  visited = visited or {}

  if visited[t] then
    return nil
  end

  visited[t] = true

  local name = string.match(path, "[^.]+")
  if not name then
    return nil
  end

  for key, value in pairs(t) do
    if key == name then
      return findTable(
        value,
        string.sub(path, #name + 2),
        visited
      )
    end
  end

  local mt = getmetatable(t)

  if t == env then
    mt = {__index = _ENV}
  end

  if type(mt) == "table" then
    if type(mt.__index) == "table" then
      return findTable(mt.__index, path, visited)
    end
  end

  return nil
end

-- Поиск доступных имён для автодополнения.
local function findKeys(t, result, prefix, name, visited)
  if type(t) ~= "table" then
    return
  end

  visited = visited or {}

  if visited[t] then
    return
  end

  visited[t] = true

  for key, value in pairs(t) do
    if type(key) == "string"
      and string.sub(key, 1, #name) == name then

      local postfix = ""

      if type(value) == "function" then
        postfix = "()"

      elseif type(value) == "table" then
        local mt = getmetatable(value)

        if type(mt) == "table" and mt.__call then
          postfix = "()"
        else
          postfix = "."
        end
      end

      result[prefix .. key .. postfix] = true
    end
  end

  local mt = getmetatable(t)

  if t == env then
    mt = {__index = _ENV}
  end

  if type(mt) == "table" and type(mt.__index) == "table" then
    findKeys(mt.__index, result, prefix, name, visited)
  end
end

-- Обработчик автодополнения.
local read_handler = {
  hint = function(line, index)
    line = line or ""

    local tail = line:sub(index)
    line = line:sub(1, index - 1)

    local path = string.match(
      line,
      "[a-zA-Z_][a-zA-Z0-9_.]*$"
    )

    if not path then
      return nil
    end

    local suffix = string.match(path, "[^.]+$") or ""

    local prefix = string.sub(
      path,
      1,
      #path - #suffix
    )

    local tbl = findTable(env, prefix)

    if not tbl then
      return nil
    end

    local keys = {}
    local hints = {}

    findKeys(
      tbl,
      keys,
      string.sub(line, 1, #line - #suffix),
      suffix
    )

    for key in pairs(keys) do
      table.insert(hints, key .. tail)
    end

    table.sort(hints)

    return hints
  end
}

-- Приветствие.
io.write(
  "\27[37m" ..
  _VERSION ..
  " — Copyright (C) 1994-2022 Lua.org, PUC-Rio\n"
)

io.write(
  "\27[33mДобро пожаловать в интерпретатор pcshopOS!\n" ..
  "Введите Lua-команду и нажмите Enter для выполнения.\n" ..
  "Начните выражение с '=' для вывода его значения.\n" ..
  "Нажмите Ctrl+D для выхода из интерпретатора.\n" ..
  "\27[37m"
)

-- Основной цикл интерпретатора.
while term.isAvailable() do
  io.write(env._PROMPT)

  local command = term.read(read_handler)

  -- Конец ввода.
  if not command then
    return
  end

  local code, reason

  if string.sub(command, 1, 1) == "=" then
    -- Вычисление выражения.
    code, reason = load(
      "return " .. string.sub(command, 2),
      "=stdin",
      "t",
      env
    )
  else
    -- Сначала пробуем выполнить выражение.
    code, reason = load(
      "return " .. command,
      "=stdin",
      "t",
      env
    )

    -- Если это не выражение, пробуем выполнить как инструкцию.
    if not code then
      code, reason = load(
        command,
        "=stdin",
        "t",
        env
      )
    end
  end

  if code then
    local result = table.pack(
      xpcall(code, debug.traceback)
    )

    if not result[1] then
      local err = result[2]

      -- Обработка штатного прерывания OpenOS.
      if type(err) == "table"
        and err.reason == "terminated" then
        os.exit(err.code)
      end

      io.stderr:write(tostring(err) .. "\n")
    else
      -- Вывод результатов выполнения.
      local success, why = pcall(function()
        local serialization = require("serialization")

        for i = 2, result.n do
          io.write(
            serialization.serialize(result[i], true),
            i < result.n and "\t" or "\n"
          )
        end

        -- Если команда ничего не вернула.
        if result.n == 1 then
          io.write("\n")
        end
      end)

      if not success then
        io.stderr:write(
          "Ошибка сериализации результата: " ..
          tostring(why) .. "\n"
        )
      end
    end
  else
    -- Ошибка компиляции Lua-кода.
    io.stderr:write(tostring(reason) .. "\n")
  end
end
