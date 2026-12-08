-- ИСПРАВЛЕНИЯ ПО ИТОГАМ ТЕСТИРОВАНИЯ (передать SQL-разработчику)
-- Применять после create.sql / trigger.sql, до test_data.sql.
-- После применения все проверки в tests.sql должны стать PASS.

-- Дефект QA-3: create.sql создаёт таблицы в схеме public, а roles.sql работает со схемой
-- llm_platform → roles.sql падает с «relation llm_platform.messages does not exist»,
-- и ролевая модель (bi_analyst, auditor) не применяется вообще.
-- Исправление — первые две строки create.sql должны быть:
--     CREATE SCHEMA IF NOT EXISTS llm_platform;
--     SET search_path TO llm_platform;
-- (run_tests.mjs делает это сам перед create.sql, иначе остальные тесты не запустить)
SET search_path TO llm_platform;

-- Дефект QA-1: у ассистента может быть несколько активных версий одновременно.
-- Запрос «Активные настройки ассистентов» тогда вернёт 2 строки — непонятно, какой промпт действует.
CREATE UNIQUE INDEX IF NOT EXISTS uq_one_active_version
    ON assistant_versions (assistant_id) WHERE is_active;

-- Дефект QA-2: сообщение/ошибка может ссылаться на версию ЧУЖОГО ассистента —
-- аудит «какой промпт был активен» становится ложным. FK этого не ловит, нужен триггер.
CREATE OR REPLACE FUNCTION check_version_matches_dialog() RETURNS TRIGGER AS $$
BEGIN
  -- NULL и несуществующие id не трогаем: их отвергнут NOT NULL и FK со своими кодами ошибок
  IF EXISTS (
      SELECT 1 FROM dialogs d, assistant_versions v
      WHERE d.id = NEW.dialog_id AND v.id = NEW.version_id
        AND v.assistant_id <> d.assistant_id) THEN
    RAISE EXCEPTION 'version_id % не принадлежит ассистенту диалога %', NEW.version_id, NEW.dialog_id
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_messages_version_check ON messages;
CREATE TRIGGER trg_messages_version_check
BEFORE INSERT OR UPDATE OF dialog_id, version_id ON messages
FOR EACH ROW EXECUTE FUNCTION check_version_matches_dialog();

DROP TRIGGER IF EXISTS trg_errors_version_check ON errors;
CREATE TRIGGER trg_errors_version_check
BEFORE INSERT OR UPDATE OF dialog_id, version_id ON errors
FOR EACH ROW EXECUTE FUNCTION check_version_matches_dialog();

-- Дефект QA-4: старую версию настроек можно отредактировать (UPDATE system_prompt),
-- и сообщения «задним числом» окажутся привязаны к другому промпту — аудит ломается.
-- Требование аналитика: «старые версии не редактируются». Разрешаем менять только is_active.
CREATE OR REPLACE FUNCTION forbid_version_edit() RETURNS TRIGGER AS $$
BEGIN
  IF (NEW.system_prompt, NEW.model, NEW.temperature, NEW.version_number, NEW.assistant_id)
     IS DISTINCT FROM
     (OLD.system_prompt, OLD.model, OLD.temperature, OLD.version_number, OLD.assistant_id) THEN
    RAISE EXCEPTION 'Версия % неизменяема: создайте новую версию', OLD.id
      USING ERRCODE = 'object_not_in_prerequisite_state';   -- 55000
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_forbid_version_edit ON assistant_versions;
CREATE TRIGGER trg_forbid_version_edit
BEFORE UPDATE ON assistant_versions
FOR EACH ROW EXECUTE FUNCTION forbid_version_edit();
