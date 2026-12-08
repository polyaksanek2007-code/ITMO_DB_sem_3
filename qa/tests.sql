-- Тесты QA: обычные запросы к базе.
-- Порядок: sql/create.sql → sql/trigger.sql → qa/test_data.sql → этот файл.
-- Над каждым запросом написано, что должно произойти. Результаты — в qa/README.md.


-- ============================================================
-- 1. Обычные запросы: база правильно работает с нормальными данными
-- ============================================================

-- 1.1 История диалога «Больничный» по порядку.
-- Ожидаем: 3 сообщения (user → tool → assistant).
SELECT role, content, tokens, cost
FROM messages
WHERE dialog_id = 2
ORDER BY sent_datetime;

-- 1.2 Триггер стоимости: cost не передавали, его должен посчитать триггер (tokens * 0.0001).
-- Ожидаем: 1200 токенов → 0.1200, 0 токенов → 0.0000.
SELECT tokens, cost
FROM messages
WHERE tokens IN (0, 1200);

-- 1.3 Расходы по ассистентам.
-- Ожидаем: HR-бот — 152 токена и 0.0227, Юрист-ассистент — 1200 токенов и 0.1200.
SELECT a.name, SUM(m.tokens) AS tokens, SUM(m.cost) AS cost
FROM messages m
JOIN dialogs d    ON d.id = m.dialog_id
JOIN assistants a ON a.id = d.assistant_id
GROUP BY a.name
ORDER BY a.name;

-- 1.4 Топ ошибок.
-- Ожидаем: TIMEOUT — 2, RATE_LIMIT — 1.
SELECT error_code, COUNT(*) AS cnt
FROM errors
GROUP BY error_code
ORDER BY cnt DESC;

-- 1.5 Поиск по JSONB: сообщения с вызовом инструмента.
-- Ожидаем: 1 сообщение с инструментом search_policy.
SELECT id, metadata -> 'tool_call' ->> 'name' AS tool
FROM messages
WHERE metadata ? 'tool_call';


-- ============================================================
-- 2. Плохие данные: база ДОЛЖНА выдать ошибку
-- ============================================================

-- 2.1 Отрицательная цена. Ожидаем: ошибка CHECK (cost >= 0).
INSERT INTO messages (dialog_id, version_id, role, content, cost)
VALUES (1, 1, 'user', 'тест', -5);

-- 2.2 Отрицательные токены. Ожидаем: ошибка CHECK (tokens >= 0).
INSERT INTO messages (dialog_id, version_id, role, content, tokens)
VALUES (1, 1, 'user', 'тест', -100);

-- 2.3 Битый JSON в metadata. Ожидаем: ошибка «invalid input syntax for type json».
INSERT INTO messages (dialog_id, version_id, role, content, metadata)
VALUES (1, 1, 'tool', 'тест', '{"tool_call": {"name": "search"');

-- 2.4 Роль, которой нет в списке. Ожидаем: ошибка CHECK (role IN ...).
INSERT INTO messages (dialog_id, version_id, role, content)
VALUES (1, 1, 'system', 'тест');

-- 2.5 Температура больше 2. Ожидаем: ошибка CHECK (temperature <= 2).
INSERT INTO assistant_versions (assistant_id, version_number, system_prompt, temperature, model)
VALUES (2, 5, 'тест', 3.0, 'gpt-4o');

-- 2.6 Повторный email. Ожидаем: ошибка UNIQUE.
INSERT INTO users (email, last_name, first_name)
VALUES ('anna@corp.ru', 'Клон', 'Анна');

-- 2.7 Пользователь без email. Ожидаем: ошибка NOT NULL.
INSERT INTO users (email, last_name, first_name)
VALUES (NULL, 'Без', 'Почты');

-- 2.8 Сообщение в несуществующий диалог. Ожидаем: ошибка внешнего ключа.
INSERT INTO messages (dialog_id, version_id, role, content)
VALUES (999, 1, 'user', 'тест');

-- 2.9 Удаление версии, по которой уже есть сообщения. Ожидаем: ошибка ON DELETE RESTRICT.
DELETE FROM assistant_versions WHERE id = 1;


-- ============================================================
-- 3. Где база повела себя НЕ так, как ожидалось
-- (эти запросы проходят, хотя по требованиям должны падать)
-- ============================================================

-- 3.1 Две активные версии у одного ассистента.
-- Требование: у ассистента не больше одной активной версии. Ожидаем: ошибка.
INSERT INTO assistant_versions (assistant_id, version_number, system_prompt, temperature, model, is_active)
VALUES (1, 3, 'Новый промпт HR', 0.5, 'gpt-4o', TRUE);

-- Проверка: сколько активных версий у HR-бота. Ожидаем: 1.
SELECT assistant_id, COUNT(*) AS active_versions
FROM assistant_versions
WHERE is_active
GROUP BY assistant_id;

-- 3.2 Правка промпта старой версии, по которой уже есть сообщения.
-- Требование: старые версии не редактируются. Ожидаем: ошибка.
UPDATE assistant_versions
SET system_prompt = 'Подменённый промпт'
WHERE id = 1;

-- Проверка: с каким промптом теперь «был отправлен» ответ из диалога «Отпуск».
-- Ожидаем: старый промпт «Ты HR-помощник. Отвечай кратко.»
SELECT m.content, v.system_prompt
FROM messages m
JOIN assistant_versions v ON v.id = m.version_id
WHERE m.dialog_id = 1 AND m.role = 'assistant';

-- 3.3 Сообщение HR-диалога, привязанное к версии ассистента-юриста.
-- Ожидаем: ошибка (версия должна принадлежать ассистенту диалога).
INSERT INTO messages (dialog_id, version_id, role, content)
VALUES (1, 3, 'assistant', 'Ответ от чужой версии');
