-- ============================================================
-- BRAINROT STEALER v2.0 - MOBILE EDITION (LUA)
-- Для Termux на Android
-- Кража контента (brainrot) с TikTok/YouTube/Instagram
-- Автоматическая переупаковка и репост в Telegram
-- ============================================================

local json = require("json")
local socket = require("socket")
local lfs = require("lfs")
local io = require("io")
local os = require("os")
local math = require("math")
local string = require("string")
local table = require("table")

-- ============================================================
-- КОНФИГУРАЦИЯ (МЕНЯЙ ПОД СЕБЯ)
-- ============================================================
local CONFIG = {
    -- Telegram (для отправки готового контента)
    telegram_token = "YOUR_BOT_TOKEN",
    telegram_chat_id = "YOUR_CHAT_ID",

    -- Список поисковых запросов (brainrot)
    search_queries = {
        "brainrot", "skibidi toilet", "sigma", "gyat",
        "rizz", "mewing", "ohio", "only in ohio",
        "cringe", "fanum tax", "grimace shake"
    },

    -- Лимиты
    max_videos_per_run = 10,
    max_duration_sec = 60,
    min_duration_sec = 5,

    -- AI-агент (локальный Ollama или OpenAI)
    ai_api_url = "http://localhost:11434/api/generate",  -- Ollama
    ai_model = "llama2", -- или "gpt-4o-mini" через OpenAI
    ai_api_key = "", -- если OpenAI

    -- Пути
    download_path = "/sdcard/brainrot/downloads/",
    output_path = "/sdcard/brainrot/output/",
    log_path = "/sdcard/brainrot/logs/",

    -- Прокси (Tor)
    use_tor = true,
    tor_proxy = "socks5://127.0.0.1:9050",

    -- Задержки (чтобы не банили)
    delay_between_requests = 5, -- секунд
    delay_between_posts = 300, -- 5 минут
}

-- ============================================================
-- ЛОГГЕР
-- ============================================================
local function log(message, level)
    level = level or "INFO"
    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local log_line = string.format("[%s] [%s] %s\n", timestamp, level, message)
    -- Вывод в консоль
    io.write(log_line)
    -- Запись в файл
    local log_file = io.open(CONFIG.log_path .. "brainrot.log", "a")
    if log_file then
        log_file:write(log_line)
        log_file:close()
    end
end

-- ============================================================
-- УТИЛИТЫ: СЕТЬ (с поддержкой Tor)
-- ============================================================
local function http_request(url, method, headers, data, use_tor)
    method = method or "GET"
    use_tor = (use_tor == nil and CONFIG.use_tor) or use_tor
    headers = headers or {}
    headers["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"

    -- Используем curl (в Termux он есть) с прокси Tor
    local cmd = string.format(
        "curl -s -X %s '%s'",
        method,
        url
    )
    -- Добавляем заголовки
    for k, v in pairs(headers) do
        cmd = cmd .. string.format(" -H '%s: %s'", k, v)
    end
    -- Добавляем данные для POST
    if data then
        cmd = cmd .. string.format(" -d '%s'", data)
    end
    -- Прокси через Tor
    if use_tor and CONFIG.tor_proxy then
        cmd = cmd .. string.format(" --proxy '%s'", CONFIG.tor_proxy)
    end
    -- Запускаем и читаем вывод
    local handle = io.popen(cmd)
    local result = handle:read("*a")
    handle:close()
    return result
end

-- ============================================================
-- УТИЛИТЫ: СКАЧИВАНИЕ ФАЙЛОВ
-- ============================================================
local function download_file(url, filepath)
    log("Скачивание: " .. url)
    local cmd = string.format(
        "curl -s -L -o '%s' '%s'",
        filepath,
        url
    )
    if CONFIG.use_tor and CONFIG.tor_proxy then
        cmd = cmd .. string.format(" --proxy '%s'", CONFIG.tor_proxy)
    end
    os.execute(cmd)
    -- Проверяем, что файл существует
    local f = io.open(filepath, "r")
    if f then
        f:close()
        log("Файл скачан: " .. filepath)
        return true
    else
        log("Ошибка скачивания: " .. url, "ERROR")
        return false
    end
end

-- ============================================================
-- УТИЛИТЫ: ГЕНЕРАЦИЯ СЛУЧАЙНЫХ ДАННЫХ
-- ============================================================
local function random_string(length)
    length = length or 8
    local chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    local result = ""
    for i = 1, length do
        local rand = math.random(1, #chars)
        result = result .. chars:sub(rand, rand)
    end
    return result
end

-- ============================================================
-- ОСНОВНАЯ ЛОГИКА: ПОИСК ВИДЕО (ИМИТАЦИЯ, ТАК КАК БЕЗ API)
-- ============================================================
-- ВНИМАНИЕ: Реальный парсинг TikTok/YouTube с мобилы сложен.
-- Используем готовые публичные API (tikwm.com, y2mate и т.п.)
-- ============================================================
local function search_tiktok(query, limit)
    limit = limit or 5
    log("Поиск TikTok по запросу: " .. query)
    local videos = {}
    -- Используем tikwm.com API
    local url = "https://tikwm.com/api/feed/search?keywords=" .. query
    local response = http_request(url, "GET", {}, nil, true)
    local data = json.decode(response)
    if data and data.code == 0 and data.data then
        for i, video in ipairs(data.data) do
            if i > limit then break end
            table.insert(videos, {
                id = video.id,
                url = "https://www.tiktok.com/@/" .. video.author.unique_id .. "/video/" .. video.id,
                description = video.title or "",
                duration = video.duration or 0,
                play_url = video.play or "",
                wmplay_url = video.wmplay or "",
                author = video.author.unique_id or "unknown"
            })
        end
    end
    return videos
end

-- ============================================================
-- ОБРАБОТКА ВИДЕО (ОБРЕЗКА, УДАЛЕНИЕ ВОДЯНОГО ЗНАКА, НАЛОЖЕНИЕ)
-- ============================================================
local function process_video(input_path, output_path, duration)
    log("Обработка видео: " .. input_path)
    -- Используем ffmpeg (должен быть установлен в Termux)
    local cmd = string.format(
        "ffmpeg -i '%s' -t %d -vf crop=1080:1920:0:0 -c:a copy '%s' 2>/dev/null",
        input_path,
        duration or CONFIG.max_duration_sec,
        output_path
    )
    os.execute(cmd)
    -- Проверяем результат
    local f = io.open(output_path, "r")
    if f then
        f:close()
        log("Видео обработано: " .. output_path)
        return true
    else
        log("Ошибка обработки видео", "ERROR")
        return false
    end
end

-- ============================================================
-- AI-АГЕНТ: ГЕНЕРАЦИЯ НОВОГО ОПИСАНИЯ И ХЭШТЕГОВ
-- ============================================================
local function generate_caption(original_description)
    log("Генерация нового описания через AI...")
    local prompt = string.format(
        "Перепиши это описание для видео в стиле brainrot (мемы, сленг, кринж):\n'%s'\n\n" ..
        "Добавь 10 виральных хэштегов. Ответ только на русском.",
        original_description
    )
    local data = json.encode({
        model = CONFIG.ai_model,
        prompt = prompt,
        stream = false
    })
    local response = http_request(CONFIG.ai_api_url, "POST", {
        ["Content-Type"] = "application/json"
    }, data, false)
    local result = json.decode(response)
    if result and result.response then
        log("AI ответ получен")
        return result.response
    else
        -- Если AI не отвечает, используем шаблон
        log("AI не отвечает, использую шаблон", "WARN")
        return "Топовый контент 🔥 Не забудь подписаться! #brainrot #sigma #gyat #rizz #mewing #ohio #cringe #skibiditoilet #fanumtax #grimaceshake"
    end
end

-- ============================================================
-- ОТПРАВКА В TELEGRAM
-- ============================================================
local function send_to_telegram(video_path, caption)
    log("Отправка в Telegram...")
    -- Используем curl для отправки видео
    local cmd = string.format(
        "curl -s -F chat_id=%s -F video=@%s -F caption='%s' " ..
        "https://api.telegram.org/bot%s/sendVideo",
        CONFIG.telegram_chat_id,
        video_path,
        caption,
        CONFIG.telegram_token
    )
    local response = os.execute(cmd)
    if response == 0 then
        log("Видео отправлено в Telegram!")
        return true
    else
        log("Ошибка отправки в Telegram", "ERROR")
        return false
    end
end

-- ============================================================
-- ОСНОВНОЙ ЦИКЛ (ОРКЕСТРАТОР)
-- ============================================================
local function main()
    log("=== BRAINROT STEALER v2.0 — START ===")
    -- Создаем папки
    os.execute("mkdir -p " .. CONFIG.download_path)
    os.execute("mkdir -p " .. CONFIG.output_path)
    os.execute("mkdir -p " .. CONFIG.log_path)

    -- Перемешиваем запросы для разнообразия
    local shuffled_queries = {}
    for i, q in ipairs(CONFIG.search_queries) do
        table.insert(shuffled_queries, q)
    end
    for i = #shuffled_queries, 2, -1 do
        local j = math.random(1, i)
        shuffled_queries[i], shuffled_queries[j] = shuffled_queries[j], shuffled_queries[i]
    end

    -- Цикл по каждому запросу
    for _, query in ipairs(shuffled_queries) do
        log("--- Обработка запроса: " .. query .. " ---")
        local videos = search_tiktok(query, CONFIG.max_videos_per_run)
        if #videos == 0 then
            log("Нет видео по запросу: " .. query, "WARN")
            goto continue
        end

        -- Обработка каждого видео
        for _, video in ipairs(videos) do
            log("Обработка видео: " .. video.url)
            -- Проверяем длительность
            if video.duration > CONFIG.max_duration_sec or video.duration < CONFIG.min_duration_sec then
                log("Пропуск: длительность " .. video.duration .. " сек не подходит", "WARN")
                goto next_video
            end

            -- Скачивание (с водяным знаком или без)
            local download_url = video.wmplay_url or video.play_url
            if not download_url or download_url == "" then
                log("Нет ссылки на скачивание", "ERROR")
                goto next_video
            end

            local temp_filename = CONFIG.download_path .. random_string(12) .. ".mp4"
            if not download_file(download_url, temp_filename) then
                goto next_video
            end

            -- Обработка (обрезка, удаление водяного знака)
            local output_filename = CONFIG.output_path .. random_string(12) .. "_processed.mp4"
            if not process_video(temp_filename, output_filename, CONFIG.max_duration_sec) then
                os.remove(temp_filename)
                goto next_video
            end

            -- Генерация нового описания через AI
            local new_caption = generate_caption(video.description)
            if not new_caption or new_caption == "" then
                new_caption = "🔥 Виральный контент! #brainrot #sigma"
            end

            -- Отправка в Telegram
            local sent = send_to_telegram(output_filename, new_caption)
            if sent then
                log("Успешно отправлено: " .. output_filename)
                -- Удаляем временные файлы
                os.remove(temp_filename)
                os.remove(output_filename)
                log("Временные файлы удалены")
            else
                log("Не удалось отправить, файлы сохранены локально", "ERROR")
            end

            -- Задержка перед следующим видео
            log("Пауза " .. CONFIG.delay_between_requests .. " сек...")
            os.execute("sleep " .. CONFIG.delay_between_requests)

            ::next_video::
        end

        ::continue::
        -- Задержка между запросами
        log("Пауза " .. CONFIG.delay_between_posts .. " сек перед следующим запросом...")
        os.execute("sleep " .. CONFIG.delay_between_posts)
    end

    log("=== BRAINROT STEALER v2.0 — FINISH ===")
end

-- ============================================================
-- ЗАПУСК
-- ============================================================
-- Инициализация случайных чисел
math.randomseed(os.time())

-- Проверка зависимостей
local function check_dependencies()
    local deps = {
        "ffmpeg", "curl", "jq"
    }
    for _, dep in ipairs(deps) do
        local handle = io.popen("which " .. dep)
        local result = handle:read("*a")
        handle:close()
        if result == "" then
            log("Зависимость не найдена: " .. dep .. ". Установите через pkg install " .. dep, "ERROR")
            os.exit(1)
        end
    end
    log("Все зависимости установлены")
end

check_dependencies()
main()
