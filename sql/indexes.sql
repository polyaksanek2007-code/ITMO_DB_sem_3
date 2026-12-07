-- 1. Индексы под историю чата

CREATE INDEX idx_messages_dialog_sent
    ON messages (dialog_id, sent_datetime ASC);

CREATE INDEX idx_dialogs_user_start
    ON dialogs (user_id, start_datetime DESC);


-- 2. Индексы под отчёт по расходам (cost по ассистенту/периоду)

CREATE INDEX idx_messages_version_sent_cost
    ON messages (version_id, sent_datetime)
    INCLUDE (cost, tokens);


CREATE INDEX idx_dialogs_user_assistant
    ON dialogs (user_id, assistant_id);

-- 3. Индексы под поиск по JSONB (metadata)

CREATE INDEX idx_messages_metadata_gin
    ON messages USING GIN (metadata jsonb_path_ops);

-- Поиск ошибок по коду и периоду
CREATE INDEX idx_errors_code_datetime
    ON errors (error_code, error_datetime DESC);

CREATE INDEX idx_errors_version_datetime
    ON errors (version_id, error_datetime DESC);

-- 4. Служебные индексы для первичных ключей

CREATE INDEX idx_messages_dialog_fk   ON messages (dialog_id);
CREATE INDEX idx_messages_version_fk  ON messages (version_id);
CREATE INDEX idx_errors_dialog_fk     ON errors (dialog_id);
CREATE INDEX idx_errors_version_fk    ON errors (version_id);
CREATE INDEX idx_dialogs_user_fk      ON dialogs (user_id);
CREATE INDEX idx_dialogs_assistant_fk ON dialogs (assistant_id);
CREATE INDEX idx_versions_assistant_fk ON assistant_versions (assistant_id);