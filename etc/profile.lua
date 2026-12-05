
-- =========================================================
-- pcshopOS: ИНИЦИАЛИЗАЦИЯ КОМАНДНОЙ ОБОЛОЧКИ
-- =========================================================
-- Настраивает терминал, команды и окружение пользователя.
--
-- Основные задачи:
--   1. Подготовка терминала.
--   2. Вывод приветственного сообщения.
--   3. Регистрация псевдонимов команд.
--   4. Настройка переменных окружения.
--   5. Установка домашнего каталога.
--   6. Загрузка пользовательской конфигурации.
-- =========================================================

local shell = require("shell")
local tty = require("tty")
local fs = require("filesystem")

-- =========================================================
-- ПОДГОТОВКА ТЕРМИНАЛА
-- =========================================================

if tty.isAvailable() and io.stdout.tty then
  -- Чёрный фон и белый текст.
  io.write("\27[40m\27[37m")

  -- Очистка экрана.
  tty.clear()
end

-- =========================================================
-- ПРИВЕТСТВЕННОЕ СООБЩЕНИЕ
-- =========================================================

local motd_path = "/etc/motd"

if fs.exists(motd_path) then
  dofile(motd_path)
end

-- =========================================================
-- ПСЕВДОНИМЫ КОМАНД
-- =========================================================

-- Работа с файлами и каталогами.
shell.setAlias("dir", "ls")
shell.setAlias("move", "mv")
shell.setAlias("rename", "mv")
shell.setAlias("copy", "cp")
shell.setAlias("del", "rm")
shell.setAlias("md", "mkdir")

-- Управление терминалом.
shell.setAlias("cls", "clear")
shell.setAlias("view", "edit -r")
shell.setAlias("help", "man")
shell.setAlias("more", "less --noback")

-- Сокращённые команды.
shell.setAlias("l", "ls -lhp")
shell.setAlias("..", "cd ..")
shell.setAlias("df", "df -h")

-- Системные инструменты.
shell.setAlias("rs", "redstone")
shell.setAlias("grep", "grep --color")

-- Сброс разрешения графического процессора.
shell.setAlias(
  "reset",
  "resolution `cat /dev/components/by-type/gpu/0/maxResolution`"
)

-- =========================================================
-- ПЕРЕМЕННЫЕ ОКРУЖЕНИЯ
-- =========================================================

-- Текстовый редактор по умолчанию.
os.setenv("EDITOR", "/bin/edit")

-- Количество сохраняемых команд истории.
os.setenv("HISTSIZE", "10")

-- Домашний каталог пользователей.
os.setenv("HOME", "/home")

-- Разделитель аргументов командной оболочки.
os.setenv("IFS", " ")

-- Каталоги руководств.
os.setenv("MANPATH", "/usr/man:.")

-- Просмотрщик текстовых файлов.
os.setenv("PAGER", "less")

-- Приглашение командной строки.
os.setenv(
  "PS1",
  "\27[40m\27[31m$HOSTNAME$HOSTNAME_SEPARATOR$PWD # \27[37m"
)

-- Цветовое оформление вывода ls.
os.setenv(
  "LS_COLORS",
  "di=0;36:fi=0:ln=0;33:*.lua=0;32"
)

-- =========================================================
-- РАБОЧИЙ КАТАЛОГ
-- =========================================================

local home = os.getenv("HOME")

if home and fs.exists(home) then
  shell.setWorkingDirectory(home)
end

-- =========================================================
-- ПОЛЬЗОВАТЕЛЬСКАЯ КОНФИГУРАЦИЯ
-- =========================================================

local home_shrc = shell.resolve(".shrc")

if home_shrc and fs.exists(home_shrc) then
  -- Находим загрузчик команды source.
  local source_path = shell.resolve("source", "lua")

  if source_path then
    local source_loader = loadfile(source_path)

    if source_loader then
      -- Ошибка пользовательской конфигурации
      -- не должна прерывать инициализацию оболочки.
      pcall(source_loader, home_shrc)
    end
  end
end

-- =========================================================
-- ИНИЦИАЛИЗАЦИЯ ЗАВЕРШЕНА
-- =========================================================
