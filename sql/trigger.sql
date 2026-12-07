CREATE OR REPLACE FUNCTION calculate_message_cost()
RETURNS TRIGGER AS $$
BEGIN
    -- если стоимость не передана, но есть токены - считаем по тарифу (например 0.0001 за токен)
    IF NEW.cost IS NULL AND NEW.tokens IS NOT NULL THEN
        NEW.cost := NEW.tokens * 0.0001;
    END IF;
    
    -- возвращаем измененную строку
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 2. триггер на таблицу сообщений (срабатывает до вставки)
CREATE TRIGGER trg_calculate_cost
BEFORE INSERT ON messages
FOR EACH ROW EXECUTE FUNCTION calculate_message_cost();