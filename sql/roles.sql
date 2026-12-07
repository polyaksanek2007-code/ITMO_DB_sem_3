-- Роли (создаются один раз)

CREATE ROLE app_service      WITH LOGIN PASSWORD 'change_me_strong';
CREATE ROLE bi_analyst       WITH LOGIN PASSWORD 'change_me_bi';
CREATE ROLE auditor          WITH LOGIN PASSWORD 'change_me_audit';
CREATE ROLE developer        WITH LOGIN PASSWORD 'change_me_dev';

-- Схема и базовые права

CREATE SCHEMA IF NOT EXISTS llm_platform;
GRANT USAGE ON SCHEMA llm_platform TO app_service, bi_analyst, auditor, developer;


-- права для app_service

GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA llm_platform TO app_service;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA llm_platform TO app_service;

-- VIEW, для bi_analyst

CREATE OR REPLACE VIEW llm_platform.v_cost_report AS
SELECT
    m.version_id,
    a.name           AS assistant_name,
    d.user_id,
    u.email          AS user_email,
    m.sent_datetime,
    m.tokens,
    m.cost,
    m.role
FROM llm_platform.messages m
JOIN llm_platform.dialogs d          ON m.dialog_id = d.id
JOIN llm_platform.users u            ON d.user_id = u.id
JOIN llm_platform.assistant_versions v ON m.version_id = v.id
JOIN llm_platform.assistants a       ON v.assistant_id = a.id;

CREATE OR REPLACE VIEW llm_platform.v_error_report AS
SELECT
    e.version_id,
    a.name           AS assistant_name,
    e.error_datetime,
    e.error_code,
    e.error_text
FROM llm_platform.errors e
JOIN llm_platform.assistant_versions v ON e.version_id = v.id
JOIN llm_platform.assistants a         ON v.assistant_id = a.id;

--права для bi_analyst
GRANT SELECT ON llm_platform.v_cost_report,
                llm_platform.v_error_report TO bi_analyst;


REVOKE ALL ON llm_platform.messages,
              llm_platform.assistant_versions FROM bi_analyst;


-- права для auditor

GRANT SELECT ON ALL TABLES IN SCHEMA llm_platform TO auditor;
REVOKE SELECT ON llm_platform.assistant_versions FROM auditor;

CREATE OR REPLACE VIEW llm_platform.v_versions_audit AS
SELECT
    v.id, v.assistant_id, v.version_number,
    v.temperature, v.model, v.is_active, v.creation_date
FROM llm_platform.assistant_versions v;

GRANT SELECT ON llm_platform.v_versions_audit TO auditor;


-- права для developer
GRANT SELECT ON ALL TABLES IN SCHEMA llm_platform TO developer;