CREATE TABLE users (
    id BIGSERIAL PRIMARY KEY,
    email VARCHAR(255) NOT NULL UNIQUE,
    last_name VARCHAR(100) NOT NULL,
    first_name VARCHAR(100) NOT NULL,
    registration_date TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE assistants (
    id BIGSERIAL PRIMARY KEY,
    name VARCHAR(255) NOT NULL UNIQUE,
    creation_date TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE assistant_versions (
    id BIGSERIAL PRIMARY KEY,
    assistant_id BIGINT NOT NULL,
    version_number INTEGER NOT NULL,
    system_prompt TEXT NOT NULL,
    temperature NUMERIC(3, 2) NOT NULL CHECK (temperature >= 0 AND temperature <= 2),
    model VARCHAR(100) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT FALSE,
    creation_date TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (assistant_id) REFERENCES assistants(id) ON DELETE CASCADE,
    UNIQUE (assistant_id, version_number)
);

CREATE TABLE dialogs (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL,
    assistant_id BIGINT NOT NULL,
    start_datetime TIMESTAMP NOT NULL,
    title VARCHAR(255),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
    FOREIGN KEY (assistant_id) REFERENCES assistants(id) ON DELETE CASCADE,
    UNIQUE (user_id, assistant_id, start_datetime)
);

CREATE TABLE messages (
    id BIGSERIAL PRIMARY KEY,
    dialog_id BIGINT NOT NULL,
    version_id BIGINT NOT NULL,
    sent_datetime TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    role VARCHAR(20) NOT NULL CHECK (role IN ('user', 'assistant', 'tool')),
    content TEXT NOT NULL,
    tokens INTEGER CHECK (tokens >= 0),
    cost NUMERIC(10, 4) CHECK (cost >= 0),
    metadata JSONB,
    FOREIGN KEY (dialog_id) REFERENCES dialogs(id) ON DELETE CASCADE,
    FOREIGN KEY (version_id) REFERENCES assistant_versions(id) ON DELETE RESTRICT
);

CREATE TABLE errors (
    id BIGSERIAL PRIMARY KEY,
    dialog_id BIGINT NOT NULL,
    version_id BIGINT NOT NULL,
    error_datetime TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    error_code VARCHAR(50) NOT NULL,
    error_text TEXT NOT NULL,
    FOREIGN KEY (dialog_id) REFERENCES dialogs(id) ON DELETE CASCADE,
    FOREIGN KEY (version_id) REFERENCES assistant_versions(id) ON DELETE RESTRICT
);
