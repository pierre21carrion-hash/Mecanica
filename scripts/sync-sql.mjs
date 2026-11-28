import { readFile, readdir, writeFile } from 'node:fs/promises';

const directory = new URL('../supabase/migrations/', import.meta.url);
const bundle = new URL('../supabase.sql', import.meta.url);
const names = (await readdir(directory)).filter(name => /^\d+_.*\.sql$/.test(name)).sort();
const files = await Promise.all(names.map(name => readFile(new URL(name, directory), 'utf8')));
const sql = '-- Generated from the ordered files in supabase/migrations. Apply those or this bundle once on a fresh Supabase project.\n\n' + files.join('');
if (process.argv.includes('--check')) {
  if (await readFile(bundle, 'utf8') !== sql) {
    console.error('supabase.sql está desactualizado. Ejecuta npm run sql:sync.');
    process.exitCode = 1;
  }
} else await writeFile(bundle, sql);
