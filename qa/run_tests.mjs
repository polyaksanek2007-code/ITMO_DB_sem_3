// Прогон тестов без установленного PostgreSQL (PostgreSQL 17 в WASM через PGlite).
//   npm i @electric-sql/pglite
//   node qa/run_tests.mjs              — схема команды как есть
//   node qa/run_tests.mjs --with-fixes — плюс исправления из qa/fixes.sql
//   node qa/run_tests.mjs --raw        — только SQL команды без правки схемы (видно дефект QA-3)
import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';
import path from 'path';

import { fileURLToPath } from 'url';
const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const read = (f) => fs.readFileSync(path.join(root, f), 'utf8');
const raw = process.argv.includes('--raw');
const steps = [
  ...(raw ? [] : [['схема llm_platform (фикс QA-3)', 'CREATE SCHEMA IF NOT EXISTS llm_platform; SET search_path TO llm_platform;']]),
  ...['sql/create.sql', 'sql/trigger.sql', 'sql/indexes.sql', 'sql/roles.sql'].map((f) => [f, read(f)]),
  ...(process.argv.includes('--with-fixes') ? [['qa/fixes.sql', read('qa/fixes.sql')]] : []),
  ...(raw ? [] : [['qa/test_data.sql', read('qa/test_data.sql')], ['qa/tests.sql', read('qa/tests.sql')]]),
];

const db = new PGlite();
let last;
for (const [name, sql] of steps) {
  try { last = await db.exec(sql); console.log('OK  ', name); }
  catch (e) { console.log('FAIL', name, '→', e.message); last = null; }
}
if (last && !raw) {
  const [table, total] = last.slice(-2).map((r) => r.rows);
  console.table(table);
  console.log(`Итого: ${total[0].pass} PASS / ${total[0].fail} FAIL`);
}
