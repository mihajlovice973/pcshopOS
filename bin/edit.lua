-- pcshopOS INSTALLER
-- Красивый установщик pcshopOS для OpenComputers
-- Совместимость: Lua 5.2

local component = require("component")
local filesystem = require("filesystem")

local OWNER = "mihajlovice973"
local REPO = "pcshopOS"

local API = "https://api.github.com/repos/"
local RAW = "https://raw.githubusercontent.com/"

local MAX_DOWNLOAD_SIZE = 10 * 1024 * 1024
local FRAME = 0

local gpu = component.isAvailable("gpu") and component.gpu or nil

local originalForeground
local originalBackground

if gpu then
  local ok, foreground, background = pcall(function()
    return gpu.getForeground(), gpu.getBackground()
  end)

  if ok then
    originalForeground = foreground
    originalBackground = background
  end
end

local unicode = require("unicode")

-- Цветовая палитра pcshopOS
local COLORS = {
  background = 0x080D18,
  panel = 0x111B2D,
  panelLight = 0x192842,
  border = 0x263D5C,

  white = 0xEAF2FF,
  gray = 0x899AB5,
  muted = 0x536782,

  blue = 0x36A3FF,
  cyan = 0x36E0D0,
  purple = 0xA77BFF,

  green = 0x48D597,
  yellow = 0xFFD166,
  red = 0xFF647C,

  barBackground = 0x26364F
}

local UI = {
  width = 80,
  height = 25,
  enabled = false
}

--------------------------------------------------
-- ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ
--------------------------------------------------

local function safeCall(fn, ...)
  if type(fn) ~= "function" then
    return false
  end

  return pcall(fn, ...)
end

local function textWidth(value)
  value = tostring(value or "")

  local ok, result = pcall(unicode.wlen, value)

  if ok and type(result) == "number" then
    return result
  end

  return #value
end

local function cutText(value, width)
  value = tostring(value or "")

  if width <= 0 then
    return ""
  end

  if textWidth(value) <= width then
    return value
  end

  if width <= 3 then
    return unicode.sub(value, 1, width)
  end

  return unicode.sub(value, 1, width - 3) .. "..."
end

local function centerText(value, width)
  value = tostring(value or "")

  local length = textWidth(value)

  if length >= width then
    return cutText(value, width)
  end

  local left = math.floor((width - length) / 2)

  return string.rep(" ", left) .. value
end

local function log(message)
  print("[pcshopOS] " .. tostring(message))
end

--------------------------------------------------
-- ГРАФИЧЕСКИЙ ИНТЕРФЕЙС
--------------------------------------------------

local function initUI()
  if not gpu then
    UI.enabled = false
    return
  end

  local ok, width, height = pcall(gpu.getResolution)

  if not ok or not width or not height then
    UI.enabled = false
    return
  end

  UI.width = width
  UI.height = height
  UI.enabled = width >= 40 and height >= 15

  if UI.enabled then
    pcall(gpu.setBackground, COLORS.background)
    pcall(gpu.setForeground, COLORS.white)
    pcall(gpu.fill, 1, 1, width, height, " ")
  end
end

local function setColor(foreground, background)
  if not UI.enabled then
    return
  end

  if foreground then
    pcall(gpu.setForeground, foreground)
  end

  if background then
    pcall(gpu.setBackground, background)
  end
end

local function drawText(x, y, value, foreground, background, maxWidth)
  if not UI.enabled then
    return
  end

  if y < 1 or y > UI.height then
    return
  end

  value = tostring(value or "")

  if maxWidth then
    value = cutText(value, maxWidth)
  end

  setColor(foreground or COLORS.white, background or COLORS.background)

  pcall(gpu.set, x, y, value)
end

local function fill(x, y, width, height, char, background, foreground)
  if not UI.enabled then
    return
  end

  if width <= 0 or height <= 0 then
    return
  end

  setColor(foreground or COLORS.white, background or COLORS.background)

  pcall(gpu.fill, x, y, width, height, char or " ")
end

local function drawPanel(x, y, width, height)
  if not UI.enabled then
    return
  end

  fill(x, y, width, height, " ", COLORS.panel)

  setColor(COLORS.border, COLORS.panel)

  local horizontal = string.rep("-", math.max(0, width - 2))

  pcall(gpu.set, x, y, "+" .. horizontal .. "+")
  pcall(gpu.set, x, y + height - 1, "+" .. horizontal .. "+")

  for line = y + 1, y + height - 2 do
    pcall(gpu.set, x, line, "|")
    pcall(gpu.set, x + width - 1, line, "|")
  end
end

local function drawBackground()
  if not UI.enabled then
    return
  end

  fill(1, 1, UI.width, UI.height, " ", COLORS.background)

  -- Декоративные линии
  for y = 2, UI.height, 4 do
    drawText(
      2,
      y,
      string.rep(".", math.max(1, UI.width - 2)),
      COLORS.muted,
      COLORS.background
    )
  end

  -- Декоративные элементы
  local symbols = {".", "+", "*", "o"}
  local count = math.min(18, math.floor(UI.width / 4))

  for i = 1, count do
    local x = ((i * 17 + FRAME * 3) % math.max(1, UI.width - 4)) + 2
    local y = ((i * 7 + FRAME) % math.max(1, UI.height - 2)) + 2

    drawText(
      x,
      y,
      symbols[(i % #symbols) + 1],
      i % 2 == 0 and COLORS.border or COLORS.muted,
      COLORS.background
    )
  end
end

local function getPanel()
  local width = math.min(68, UI.width - 4)
  local height = math.min(19, UI.height - 4)

  return {
    x = math.floor((UI.width - width) / 2) + 1,
    y = math.floor((UI.height - height) / 2) + 1,
    width = width,
    height = height
  }
end

local function drawProgressBar(x, y, width, progress, total)
  if not UI.enabled then
    return
  end

  total = math.max(1, tonumber(total) or 1)
  progress = math.max(0, math.min(progress or 0, total))

  local ratio = progress / total
  local filled = math.floor(width * ratio)

  fill(x, y, width, 1, " ", COLORS.barBackground)

  if filled > 0 then
    fill(x, y, filled, 1, " ", COLORS.blue)
  end

  local percent = math.floor(ratio * 100)

  drawText(
    x + width + 2,
    y,
    tostring(percent) .. "%",
    COLORS.cyan,
    COLORS.panel
  )
end

local function drawScreen(data)
  data = data or {}

  FRAME = FRAME + 1

  if not UI.enabled then
    return
  end

  drawBackground()

  local panel = getPanel()

  drawPanel(panel.x, panel.y, panel.width, panel.height)

  local center = panel.x + math.floor(panel.width / 2)

  -- Заголовок
  drawText(
    center - 5,
    panel.y + 1,
    "pcshopOS",
    COLORS.blue,
    COLORS.panel
  )

  drawText(
    center - 12,
    panel.y + 2,
    "INSTALLATION SYSTEM",
    COLORS.gray,
    COLORS.panel
  )

  fill(
    panel.x + 3,
    panel.y + 4,
    panel.width - 6,
    1,
    "-",
    COLORS.border
  )

  -- Анимированный индикатор
  local animation = {
    "[        ]",
    "[=       ]",
    "[==      ]",
    "[===     ]",
    "[====    ]",
    "[=====   ]",
    "[======  ]",
    "[======= ]",
    "[========]",
    "[ =======]",
    "[  ======]",
    "[   =====]",
    "[    ====]",
    "[     ===]",
    "[      ==]",
    "[       =]"
  }

  local spinner = animation[(FRAME % #animation) + 1]

  drawText(
    panel.x + 4,
    panel.y + 6,
    spinner,
    COLORS.cyan,
    COLORS.panel
  )

  drawText(
    panel.x + 16,
    panel.y + 6,
    data.title or "Подготовка установщика...",
    COLORS.white,
    COLORS.panel,
    panel.width - 21
  )

  drawText(
    panel.x + 4,
    panel.y + 8,
    data.status or "Ожидание...",
    COLORS.gray,
    COLORS.panel,
    panel.width - 8
  )

  drawText(
    panel.x + 4,
    panel.y + 10,
    data.detail or "",
    COLORS.muted,
    COLORS.panel,
    panel.width - 8
  )

  local barWidth = math.max(10, panel.width - 19)

  drawProgressBar(
    panel.x + 4,
    panel.y + 12,
    barWidth,
    data.progress or 0,
    data.total or 1
  )

  drawText(
    panel.x + 4,
    panel.y + 14,
    "Загружено: " .. tostring(data.installed or 0),
    COLORS.green,
    COLORS.panel
  )

  drawText(
    panel.x + 25,
    panel.y + 14,
    "Ошибок: " .. tostring(data.errors or 0),
    (data.errors or 0) > 0 and COLORS.red or COLORS.gray,
    COLORS.panel
  )

  fill(
    panel.x + 3,
    panel.y + panel.height - 3,
    panel.width - 6,
    1,
    "-",
    COLORS.border
  )

  drawText(
    center - 13,
    panel.y + panel.height - 2,
    "pcshopOS  |  GitHub Installer",
    COLORS.muted,
    COLORS.panel
  end

local function updateScreen(data)
  if UI.enabled then
    drawScreen(data)
  end
end

local function showMessage(title, message, color)
  if not UI.enabled then
    log(title .. ": " .. message)
    return
  end

  drawScreen({
    title = title,
    status = message,
    detail = "",
    progress = 1,
    total = 1
  })

  local panel = getPanel()

  drawText(
    panel.x + 4,
    panel.y + 10,
    "Нажми Enter для продолжения",
    color or COLORS.cyan,
    COLORS.panel
  )
end

--------------------------------------------------
-- JSON-ПАРСЕР
--------------------------------------------------

local function decodeJSON(source)
  if type(source) ~= "string" then
    error("Ожидалась строка JSON")
  end

  local position = 1

  local function skipWhitespace()
    while position <= #source
      and source:sub(position, position):match("%s") do
      position = position + 1
    end
  end

  local parseValue

  local function parseString()
    if source:sub(position, position) ~= '"' then
      error("Ожидалась JSON-строка")
    end

    position = position + 1

    local output = {}

    while position <= #source do
      local char = source:sub(position, position)
      position = position + 1

      if char == '"' then
        return table.concat(output)
      end

      if char == "\\" then
        local escaped = source:sub(position, position)
        position = position + 1

        local replacements = {
          ['"'] = '"',
          ["\\"] = "\\",
          ["/"] = "/",
          ["b"] = "\b",
          ["f"] = "\f",
          ["n"] = "\n",
          ["r"] = "\r",
          ["t"] = "\t"
        }

        if escaped == "u" then
          local hex = source:sub(position, position + 3)

          if not hex:match("^%x%x%x%x$") then
            error("Некорректная Unicode-последовательность JSON")
          end

          position = position + 4

          local code = tonumber(hex, 16)

          if code and code < 128 then
            output[#output + 1] = string.char(code)
          else
            output[#output + 1] = "?"
          end
        else
          output[#output + 1] = replacements[escaped] or escaped
        end
      else
        output[#output + 1] = char
      end
    end

    error("Незакрытая JSON-строка")
  end

  parseValue = function()
    skipWhitespace()

    local char = source:sub(position, position)

    if char == '"' then
      return parseString()
    end

    if char == "{" then
      position = position + 1

      local object = {}

      skipWhitespace()

      if source:sub(position, position) == "}" then
        position = position + 1
        return object
      end

      while true do
        skipWhitespace()

        local key = parseString()

        skipWhitespace()

        if source:sub(position, position) ~= ":" then
          error("Ожидалось двоеточие в JSON")
        end

        position = position + 1

        object[key] = parseValue()

        skipWhitespace()

        local separator = source:sub(position, position)
        position = position + 1

        if separator == "}" then
          break
        end

        if separator ~= "," then
          error("Некорректный объект JSON")
        end
      end

      return object
    end

    if char == "[" then
      position = position + 1

      local array = {}

      skipWhitespace()

      if source:sub(position, position) == "]" then
        position = position + 1
        return array
      end

      while true do
        array[#array + 1] = parseValue()

        skipWhitespace()

        local separator = source:sub(position, position)
        position = position + 1

        if separator == "]" then
          break
        end

        if separator ~= "," then
          error("Некорректный массив JSON")
        end
      end

      return array
    end

    local rest = source:sub(position)

    if rest:match("^true") then
      position = position + 4
      return true
    end

    if rest:match("^false") then
      position = position + 5
      return false
    end

    if rest:match("^null") then
      position = position + 4
      return nil
    end

    local number = rest:match(
      "^-?%d+%.?%d*[eE]?[+-]?%d*"
    )

    if number and number ~= "" then
      position = position + #number
      return tonumber(number)
    end

    error("Неизвестное значение JSON")
  end

  local result = parseValue()

  skipWhitespace()

  if position <= #source then
    error("Лишние данные после JSON")
  end

  return result
end

--------------------------------------------------
-- КОДИРОВАНИЕ URL
--------------------------------------------------

local function encodePath(path)
  return (path:gsub("([^%w%-%_%.%~/])", function(char)
    return string.format("%%%02X", char:byte())
  end))
end

local function encodeBranch(branch)
  return (branch:gsub("([^%w%-%_%.~])", function(char)
    return string.format("%%%02X", char:byte())
  end))
end

--------------------------------------------------
-- ЗАГРУЗКА ИЗ ИНТЕРНЕТА
--------------------------------------------------

local function download(url, callback)
  local internet = component.internet

  if not internet then
    return nil, "Интернет-компонент недоступен"
  end

  local ok, handle = pcall(function()
    return internet.request(url, nil, {
      ["User-Agent"] = "pcshopOS-Installer",
      ["Accept"] = "application/vnd.github+json"
    })
  end)

  if not ok then
    return nil, tostring(handle)
  end

  if not handle then
    return nil, "Не удалось открыть HTTP-соединение"
  end

  local chunks = {}
  local size = 0

  while true do
    local readOK, data, reason = pcall(handle.read, 8192)

    if not readOK then
      pcall(handle.close)
      return nil, tostring(data)
    end

    if data then
      size = size + #data

      if size > MAX_DOWNLOAD_SIZE then
        pcall(handle.close)
        return nil, "Размер ответа превышает 10 МБ"
      end

      chunks[#chunks + 1] = data

      if callback then
        pcall(callback, size)
      end
    elseif reason then
      pcall(handle.close)
      return nil, tostring(reason)
    else
      break
    end
  end

  pcall(handle.close)

  return table.concat(chunks)
end

--------------------------------------------------
-- ПРОВЕРКА ПУТЕЙ
--------------------------------------------------

local function validPath(path)
  if type(path) ~= "string" or path == "" then
    return false
  end

  if path:sub(1, 1) == "/" then
    return false
  end

  if path:find("\\", 1, true) then
    return false
  end

  if path:find("%z") then
    return false
  end

  for part in path:gmatch("[^/]+") do
    if part == ".." or part == "." then
      return false
    end
  end

  if path == ".git" or path:match("^%.git/") then
    return false
  end

  return true
end

--------------------------------------------------
-- СОХРАНЕНИЕ ФАЙЛОВ
--------------------------------------------------

local function save(path, data)
  local directory = filesystem.path(path)

  if directory and directory ~= "" and not filesystem.exists(directory) then
    local ok, reason = filesystem.makeDirectory(directory)

    if not ok and not filesystem.isDirectory(directory) then
      return false, reason or "Не удалось создать каталог"
    end
  end

  if filesystem.exists(path) and filesystem.isDirectory(path) then
    return false, "На месте файла уже существует каталог"
  end

  local file, reason = io.open(path, "wb")

  if not file then
    return false, reason or "Не удалось открыть файл для записи"
  end

  local writeOK, writeError = file:write(data)

  local closeOK, closeError = file:close()

  if not writeOK then
    return false, writeError or "Ошибка записи файла"
  end

  if closeOK == nil or closeOK == false then
    return false, closeError or "Ошибка закрытия файла"
  end

  return true
end

--------------------------------------------------
-- ОСНОВНАЯ УСТАНОВКА
--------------------------------------------------

local function main()
  initUI()

  if not component.isAvailable("internet") then
    error("Интернет-компонент не обнаружен")
  end

  if UI.enabled then
    drawScreen({
      title = "Запуск установщика",
      status = "Подготовка к установке pcshopOS...",
      detail = "Проверка компонентов системы",
      progress = 0,
      total = 1
    })
  else
    log("Установщик pcshopOS")
  end

  ------------------------------------------------
  -- ПОЛУЧЕНИЕ ИНФОРМАЦИИ О РЕПОЗИТОРИИ
  ------------------------------------------------

  updateScreen({
    title = "Подключение к GitHub",
    status = "Получение информации о репозитории...",
    detail = OWNER .. "/" .. REPO,
    progress = 0,
    total = 1
  })

  local info, infoError = download(
    API .. OWNER .. "/" .. REPO
  )

  if not info then
    error("GitHub недоступен: " .. tostring(infoError))
  end

  local jsonOK, repository = pcall(decodeJSON, info)

  if not jsonOK then
    error("Ошибка чтения ответа GitHub: " .. tostring(repository))
  end

  if type(repository) ~= "table" or not repository.default_branch then
    error("Не удалось определить основную ветку репозитория")
  end

  local branch = repository.default_branch

  updateScreen({
    title = "Репозиторий найден",
    status = "Основная ветка: " .. branch,
    detail = "Подготовка списка файлов...",
    progress = 1,
    total = 1
  })

  ------------------------------------------------
  -- ПОЛУЧЕНИЕ СПИСКА ФАЙЛОВ
  ------------------------------------------------

  local treeURL = API .. OWNER .. "/" .. REPO
    .. "/git/trees/" .. encodeBranch(branch)
    .. "?recursive=1"

  local treeText, treeError = download(treeURL)

  if not treeText then
    error("Не удалось получить список файлов: " .. tostring(treeError))
  end

  local treeOK, tree = pcall(decodeJSON, treeText)

  if not treeOK then
    error("Ошибка обработки списка файлов: " .. tostring(tree))
  end

  if type(tree) ~= "table" or type(tree.tree) ~= "table" then
    error("GitHub не вернул дерево файлов")
  end

  local files = {}

  for _, entry in ipairs(tree.tree) do
    if type(entry) == "table"
      and entry.type == "blob"
      and validPath(entry.path)
      and not entry.path:match("^%.")
      and not entry.path:match("/%.") then

      files[#files + 1] = entry.path
    end
  end

  table.sort(files)

  if #files == 0 then
    error("В репозитории не найдено доступных файлов")
  end

  ------------------------------------------------
  -- ПОДТВЕРЖДЕНИЕ УСТАНОВКИ
  ------------------------------------------------

  if UI.enabled then
    drawScreen({
      title = "Готово к установке",
      status = "Репозиторий успешно проверен",
      detail = "Найдено файлов: " .. #files,
      progress = 1,
      total = 1
    })

    local panel = getPanel()

    drawText(
      panel.x + 4,
      panel.y + 10,
      "Установить pcshopOS в корневой каталог / ?",
      COLORS.yellow,
      COLORS.panel
    )

    drawText(
      panel.x + 4,
      panel.y + 12,
      "Введи y для продолжения или n для отмены",
      COLORS.gray,
      COLORS.panel
    )
  else
    print("")
    print("Найдено файлов: " .. #files)
    print("Установить pcshopOS в корневой каталог / ?")
  end

  io.write("Начать установку? [y/N]: ")

  local answer = (io.read() or ""):lower()

  if answer ~= "y"
    and answer ~= "yes"
    and answer ~= "д"
    and answer ~= "да" then

    showMessage(
      "Установка отменена",
      "Файлы системы не изменялись",
      COLORS.yellow
    )

    print("Установка отменена.")
    return
  end

  ------------------------------------------------
  -- ЗАГРУЗКА И УСТАНОВКА ФАЙЛОВ
  ------------------------------------------------

  local installed = 0
  local errors = 0
  local total = #files

  for index, path in ipairs(files) do
    local url = RAW .. OWNER .. "/" .. REPO
      .. "/" .. encodePath(branch)
      .. "/" .. encodePath(path)

    updateScreen({
      title = "Установка pcshopOS",
      status = "Загрузка файла " .. index .. " из " .. total,
      detail = path,
      progress = index - 1,
      total = total,
      installed = installed,
      errors = errors
    })

    local data, downloadError = download(url)

    if not data then
      errors = errors + 1

      updateScreen({
        title = "Ошибка загрузки",
        status = path,
        detail = tostring(downloadError),
        progress = index,
        total = total,
        installed = installed,
        errors = errors
      })
    else
      local target = filesystem.concat("/", path)

      local saveOK, saveError = save(target, data)

      if saveOK then
        installed = installed + 1
      else
        errors = errors + 1

        updateScreen({
          title = "Ошибка сохранения",
          status = path,
          detail = tostring(saveError),
          progress = index,
          total = total,
          installed = installed,
          errors = errors
        })
      end
    end

    updateScreen({
      title = "Установка pcshopOS",
      status = "Обработано файлов: " .. index .. " / " .. total,
      detail = path,
      progress = index,
      total = total,
      installed = installed,
      errors = errors
    })
  end

  ------------------------------------------------
  -- ЗАВЕРШЕНИЕ
  ------------------------------------------------

  if errors == 0 then
    updateScreen({
      title = "Установка завершена!",
      status = "pcshopOS успешно установлена",
      detail = "Все файлы загружены и сохранены",
      progress = total,
      total = total,
      installed = installed,
      errors = errors
    })

    if UI.enabled then
      local panel = getPanel()

      drawText(
        panel.x + 4,
        panel.y + 16,
        "Для запуска новой системы выполни reboot",
        COLORS.green,
        COLORS.panel
      )
    end

    print("")
    log("Установка успешно завершена!")
    log("Установлено файлов: " .. installed)
    log("Ошибок: 0")
    log("Выполни reboot для перезагрузки компьютера")
  else
    updateScreen({
      title = "Установка завершена с ошибками",
      status = "Не все файлы удалось установить",
      detail = "Проверь подключение и повтори установку",
      progress = total,
      total = total,
      installed = installed,
      errors = errors
    })

    print("")
    log("Установка завершена с ошибками")
    log("Установлено файлов: " .. installed)
    log("Ошибок: " .. errors)
    log("Повтори установку после устранения ошибок")
  end
end

--------------------------------------------------
-- ЗАПУСК И ОБРАБОТКА ОШИБОК
--------------------------------------------------

local ok, err = pcall(main)

if not ok then
  local message = tostring(err)

  if UI.enabled then
    drawScreen({
      title = "Критическая ошибка",
      status = cutText(message, UI.width - 15),
      detail = "Установка была остановлена",
      progress = 0,
      total = 1,
      errors = 1
    })

    local panel = getPanel()

    drawText(
      panel.x + 4,
      panel.y + 14,
      "Проверь подключение и повтори попытку",
      COLORS.red,
      COLORS.panel
    )
  end

  print("")
  log("КРИТИЧЕСКАЯ ОШИБКА: " .. message)
end

if gpu then
  if originalBackground ~= nil then
    pcall(gpu.setBackground, originalBackground)
  end

  if originalForeground ~= nil then
    pcall(gpu.setForeground, originalForeground)
  end
end

