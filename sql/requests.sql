-- список всех диалогов юзера
SELECT 
    d.id AS dialog_id,
    d.title,
    d.start_datetime
FROM dialogs d
JOIN users u ON d.user_id = u.id
WHERE u.email = 'student@example.com'
ORDER BY d.start_datetime DESC;

-- все сообщения определенного диалога
SELECT 
    role,
    content,
    tokens,
    sent_datetime
FROM messages
WHERE dialog_id = 42 
ORDER BY sent_datetime ASC;

-- активная версия ассистента
SELECT 
    a.name AS assistant_name,
    v.version_number,
    v.model,
    v.system_prompt
FROM assistant_versions v
JOIN assistants a ON v.assistant_id = a.id
WHERE v.is_active = TRUE;