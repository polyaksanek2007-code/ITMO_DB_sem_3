-- АВТОТЕСТЫ БД — Тестировщик / QA
-- Запуск: см. qa/README.md (после test_data.sql)
-- Каждая «плохая» вставка выполняется в отдельной подтранзакции и откатывается,
-- поэтому тесты не портят данные. В конце — таблица PASS/FAIL.
SET search_path TO llm_platform;

DROP TABLE IF EXISTS pg_temp.qa_results;
CREATE TEMP TABLE qa_results (n serial, check_id text, test text, expected text, got text, status text);

-- Выполняет SQL и проверяет, что БД отвергла его с нужным кодом ошибки (SQLSTATE).
CREATE OR REPLACE FUNCTION pg_temp.qa_expect_error(p_check text, p_test text, p_sql text, p_state text)
RETURNS void AS $$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'QA001';          -- прошло, а не должно было → откатываем и FAIL
  EXCEPTION WHEN OTHERS THEN
    v_state := SQLSTATE;
  END;
  INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
  VALUES (p_check, p_test, p_state, CASE v_state WHEN 'QA001' THEN 'принято БД' ELSE v_state END,
          CASE WHEN v_state = p_state THEN 'PASS' ELSE 'FAIL' END);
END $$ LANGUAGE plpgsql;

-- Проверяет, что запрос вернул ожидаемое значение.
CREATE OR REPLACE FUNCTION pg_temp.qa_expect_value(p_check text, p_test text, p_sql text, p_expected text)
RETURNS void AS $$
DECLARE v_got text;
BEGIN
  EXECUTE p_sql INTO v_got;
  INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
  VALUES (p_check, p_test, p_expected, coalesce(v_got, 'NULL'),
          CASE WHEN v_got IS NOT DISTINCT FROM p_expected THEN 'PASS' ELSE 'FAIL' END);
END $$ LANGUAGE plpgsql;

-- SQLSTATE: 23505 unique, 23503 FK, 23001 RESTRICT, 23514 check, 23502 not null, 42501 нет прав
-- ── 1. Дубликаты (естественные ключи из ER → UNIQUE) ──────────────────────────
SELECT pg_temp.qa_expect_error('1', 'Повторный email пользователя',
  $q$INSERT INTO users(email, last_name, first_name) VALUES ('anna@corp.ru', 'Клон', 'Клон')$q$, '23505');
SELECT pg_temp.qa_expect_error('1', 'Повторное имя ассистента',
  $q$INSERT INTO assistants(name) VALUES ('HR-бот')$q$, '23505');
SELECT pg_temp.qa_expect_error('1', 'Повторный номер версии у ассистента',
  $q$INSERT INTO assistant_versions(assistant_id, version_number, model, system_prompt, temperature)
     VALUES (1, 2, 'x', 'x', 1)$q$, '23505');

-- ── 2. NULL в обязательных полях ─────────────────────────────────────────────
SELECT pg_temp.qa_expect_error('2', 'Пользователь без email',
  $q$INSERT INTO users(email, last_name, first_name) VALUES (NULL, 'Без', 'Почты')$q$, '23502');
SELECT pg_temp.qa_expect_error('2', 'Сообщение без роли',
  $q$INSERT INTO messages(dialog_id, version_id, role, content) VALUES (1, 1, NULL, 'x')$q$, '23502');
SELECT pg_temp.qa_expect_error('2', 'Сообщение без версии настроек (аудит!)',
  $q$INSERT INTO messages(dialog_id, version_id, role, content) VALUES (1, NULL, 'user', 'x')$q$, '23502');

-- ── 3. CHECK-ограничения и границы ───────────────────────────────────────────
SELECT pg_temp.qa_expect_error('3', 'temperature = 2.01 (выше границы)',
  $q$INSERT INTO assistant_versions(assistant_id, version_number, model, system_prompt, temperature)
     VALUES (2, 9, 'x', 'x', 2.01)$q$, '23514');
SELECT pg_temp.qa_expect_error('3', 'temperature = -0.1 (ниже границы)',
  $q$INSERT INTO assistant_versions(assistant_id, version_number, model, system_prompt, temperature)
     VALUES (2, 9, 'x', 'x', -0.1)$q$, '23514');
SELECT pg_temp.qa_expect_error('3', 'role = ''system'' (нет в списке)',
  $q$INSERT INTO messages(dialog_id, version_id, role, content) VALUES (1, 1, 'system', 'x')$q$, '23514');
SELECT pg_temp.qa_expect_error('3', 'tokens = -1',
  $q$INSERT INTO messages(dialog_id, version_id, role, content, tokens) VALUES (1, 1, 'user', 'x', -1)$q$, '23514');
SELECT pg_temp.qa_expect_error('3', 'cost = -0.01',
  $q$INSERT INTO messages(dialog_id, version_id, role, content, cost) VALUES (1, 1, 'user', 'x', -0.01)$q$, '23514');
SELECT pg_temp.qa_expect_value('3', 'Границы temperature 0 и 2 приняты (данные загружены)',
  $q$SELECT count(*)::text FROM assistant_versions WHERE temperature IN (0, 2)$q$, '2');

-- ── 4. Ссылочная целостность: FK, RESTRICT, CASCADE ──────────────────────────
SELECT pg_temp.qa_expect_error('4', 'Сообщение в несуществующий диалог',
  $q$INSERT INTO messages(dialog_id, version_id, role, content) VALUES (999, 1, 'user', 'x')$q$, '23503');
SELECT pg_temp.qa_expect_error('4', 'Ошибка с несуществующей версией',
  $q$INSERT INTO errors(dialog_id, version_id, error_code, error_text) VALUES (1, 999, 'X', 'x')$q$, '23503');
SELECT pg_temp.qa_expect_error('4', 'Удалить версию, по которой есть сообщения (RESTRICT)',
  $q$DELETE FROM assistant_versions WHERE id = 1$q$, '23001');
-- CASCADE: удаляем диалог внутри подтранзакции и считаем, сколько сообщений осталось
DO $$
DECLARE v int;
BEGIN
  BEGIN
    DELETE FROM dialogs WHERE id = 3;
    SELECT count(*) INTO v FROM messages WHERE dialog_id = 3;
    RAISE EXCEPTION USING ERRCODE = 'QA002', MESSAGE = v::text;  -- откат удаления
  EXCEPTION WHEN SQLSTATE 'QA002' THEN
    INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
    VALUES ('4', 'Удаление диалога каскадно удаляет его сообщения', '0', SQLERRM,
            CASE WHEN SQLERRM = '0' THEN 'PASS' ELSE 'FAIL' END);
  END;
END $$;

-- ── 5. Деньги и триггер стоимости ────────────────────────────────────────────
SELECT pg_temp.qa_expect_value('5', 'Триггер: 1200 токенов, cost не передан → 0.1200',
  $q$SELECT cost::text FROM messages WHERE tokens = 1200$q$, '0.1200');
SELECT pg_temp.qa_expect_value('5', 'Триггер не перезаписывает переданный cost',
  $q$SELECT cost::text FROM messages WHERE metadata ? 'tool_call'$q$, '0.0050');
SELECT pg_temp.qa_expect_value('5', '0 токенов → cost = 0, а не NULL',
  $q$SELECT cost::text FROM messages WHERE tokens = 0$q$, '0.0000');
SELECT pg_temp.qa_expect_value('5', 'Сумма копеек без ошибок округления (NUMERIC, не FLOAT)',
  $q$SELECT (SUM(cost) = 0.1427)::text FROM messages$q$, 'true');
SELECT pg_temp.qa_expect_value('7', 'roles.sql применился: представления в схеме llm_platform',
  $q$SELECT count(*)::text FROM information_schema.views WHERE table_schema = 'llm_platform'$q$, '3');
SELECT pg_temp.qa_expect_value('5', 'Тип cost — numeric',
  $q$SELECT data_type FROM information_schema.columns
     WHERE table_schema = 'llm_platform' AND table_name = 'messages' AND column_name = 'cost'$q$, 'numeric');

-- ── 6. Бизнес-правила аудита версий (дыры, которые не закрыты CHECK/FK) ──────
SELECT pg_temp.qa_expect_error('6', 'Вторая активная версия у одного ассистента',
  $q$INSERT INTO assistant_versions(assistant_id, version_number, model, system_prompt, temperature, is_active)
     VALUES (1, 3, 'x', 'x', 1, TRUE)$q$, '23505');
SELECT pg_temp.qa_expect_error('6', 'Сообщение HR-диалога с версией Юриста',
  $q$INSERT INTO messages(dialog_id, version_id, role, content) VALUES (1, 3, 'user', 'x')$q$, '23514');

-- Битый JSON в metadata: JSONB должен отвергнуть невалидную строку (22P02)
SELECT pg_temp.qa_expect_error('6', 'Битый JSON в metadata',
  $q$INSERT INTO messages(dialog_id, version_id, role, content, metadata)
     VALUES (2, 2, 'tool', 'x', '{"tool_call": {"name": "search"')$q$, '22P02');
-- Правка старого промпта: версия, по которой уже есть сообщения, должна быть неизменяемой
SELECT pg_temp.qa_expect_error('6', 'Правка system_prompt старой версии (по ней есть сообщения)',
  $q$UPDATE assistant_versions SET system_prompt = 'Подменённый промпт' WHERE id = 1$q$, '55000');
SELECT pg_temp.qa_expect_value('6', 'Переключение is_active у версии разрешено',
  $q$WITH u AS (UPDATE assistant_versions SET is_active = FALSE WHERE id = 3 RETURNING 1)
     SELECT count(*)::text FROM u$q$, '1');

-- ── 7. Безопасность: BI-аналитик не читает тексты чатов ──────────────────────
DO $$
DECLARE v_state text;
BEGIN
  BEGIN
    SET LOCAL ROLE bi_analyst;
    PERFORM 1 FROM llm_platform.messages LIMIT 1;
    v_state := 'доступ есть';
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE;
  END;
  RESET ROLE;
  INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
  VALUES ('7', 'bi_analyst: SELECT из messages запрещён', '42501', v_state,
          CASE WHEN v_state = '42501' THEN 'PASS' ELSE 'FAIL' END);

  BEGIN
    SET LOCAL ROLE bi_analyst;
    PERFORM 1 FROM llm_platform.v_cost_report LIMIT 1;
    v_state := 'ok';
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE;
  END;
  RESET ROLE;
  INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
  VALUES ('7', 'bi_analyst: отчёт v_cost_report доступен', 'ok', v_state,
          CASE WHEN v_state = 'ok' THEN 'PASS' ELSE 'FAIL' END);

  BEGIN
    SET LOCAL ROLE auditor;
    PERFORM system_prompt FROM llm_platform.assistant_versions LIMIT 1;
    v_state := 'доступ есть';
  EXCEPTION WHEN OTHERS THEN v_state := SQLSTATE;
  END;
  RESET ROLE;
  INSERT INTO pg_temp.qa_results(check_id, test, expected, got, status)
  VALUES ('7', 'auditor: system_prompt в assistant_versions скрыт', '42501', v_state,
          CASE WHEN v_state = '42501' THEN 'PASS' ELSE 'FAIL' END);
END $$;

-- ── Итог ─────────────────────────────────────────────────────────────────────
SELECT check_id AS "№", test AS "Проверка", expected AS "Ожидали", got AS "Получили", status AS "Итог"
FROM pg_temp.qa_results ORDER BY check_id, n;

SELECT count(*) FILTER (WHERE status = 'PASS') AS pass,
       count(*) FILTER (WHERE status = 'FAIL') AS fail
FROM pg_temp.qa_results;
