-- ТЕСТОВЫЕ ДАННЫЕ (позитивный набор) — Тестировщик / QA
-- Запуск: см. qa/README.md (после create.sql, trigger.sql, indexes.sql, roles.sql)
SET search_path TO llm_platform;

TRUNCATE errors, messages, dialogs, assistant_versions, assistants, users RESTART IDENTITY CASCADE;

INSERT INTO users (email, last_name, first_name) VALUES
  ('anna@corp.ru',  'Смирнова', 'Анна'),
  ('ivan@corp.ru',  'Петров',   'Иван'),
  ('olga@corp.ru',  'Ким',      'Ольга');

INSERT INTO assistants (name) VALUES
  ('HR-бот'),
  ('Юрист-ассистент');

-- У HR-бота две версии: v1 (старая) и v2 (активная). Граничные температуры 0 и 2 — должны пройти.
INSERT INTO assistant_versions (assistant_id, version_number, model, system_prompt, temperature, is_active, creation_date) VALUES
  (1, 1, 'gpt-4o-mini',   'Ты HR-помощник. Отвечай кратко.',        0.00, FALSE, '2026-11-01 10:00'),
  (1, 2, 'claude-sonnet', 'Ты HR-помощник. Ссылайся на регламенты.', 0.70, TRUE,  '2026-11-15 10:00'),
  (2, 1, 'gpt-4o',        'Ты юрист. Не давай гарантий.',           2.00, TRUE,  '2026-11-01 10:00');

INSERT INTO dialogs (user_id, assistant_id, start_datetime, title) VALUES
  (1, 1, '2026-11-10 09:00', 'Отпуск'),   -- Анна ↔ HR-бот, ещё на версии 1
  (1, 1, '2026-11-20 09:00', 'Больничный'),   -- Анна ↔ HR-бот, уже на версии 2
  (2, 2, '2026-11-21 14:00', NULL);   -- Иван ↔ Юрист

-- cost не передаём у части сообщений — его должен посчитать триггер (tokens * 0.0001)
INSERT INTO messages (dialog_id, version_id, role, content, tokens, cost, metadata, sent_datetime) VALUES
  (1, 1, 'user',      'Сколько дней отпуска?',         12, NULL,   NULL, '2026-11-10 09:00:01'),
  (1, 1, 'assistant', '28 календарных дней.',          40, NULL,   '{"citations":[{"doc":"ТК РФ","art":115}]}', '2026-11-10 09:00:03'),
  (2, 2, 'user',      'Как оформить больничный?',      15, NULL,   NULL, '2026-11-20 09:00:01'),
  (2, 2, 'tool',      '{"result":"policy found"}',     30, 0.0050, '{"tool_call":{"name":"search_policy","args":{"q":"больничный"}}}', '2026-11-20 09:00:02'),
  (2, 2, 'assistant', 'Пришлите номер ЭЛН в HR.',      55, 0.0110, '{"citations":[{"doc":"Регламент HR-7"}]}', '2026-11-20 09:00:04'),
  (3, 3, 'user',      'Проверь договор аренды',         0, NULL,   NULL, '2026-11-21 14:00:01'), -- граница: 0 токенов
  (3, 3, 'assistant', 'Пункт 4.2 рискованный.',      1200, NULL,   NULL, '2026-11-21 14:00:09');

INSERT INTO errors (dialog_id, version_id, error_code, error_text, error_datetime) VALUES
  (2, 2, 'RATE_LIMIT', '429 Too Many Requests', '2026-11-20 09:01:00'),
  (3, 3, 'TIMEOUT',    'LLM не ответила за 30с', '2026-11-21 14:01:00'),
  (3, 3, 'TIMEOUT',    'LLM не ответила за 30с', '2026-11-21 14:02:00');
