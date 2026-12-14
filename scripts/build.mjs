import './local-env.mjs';
import { copyFile, mkdir, rm, writeFile } from 'node:fs/promises';
import { readSettings } from '../server/settings.mjs';

const config = readSettings();
const dist = new URL('../dist/', import.meta.url);
const vendor = new URL('vendor/', dist);
const publicFiles = [
  'index.html', 'admin.html', 'restablecer.html', 'restablecer.js', 'config.js', 'shared.js',
  'app.js', 'catalog-search.js', '404.html', '404.js', 'admin.js', 'style.css', 'customer.css', 'admin.css', 'hero.jpg',
  'market-ui.js', 'market.css', 'workspace.html', 'workspace.js', 'provider.js', 'ops-extended.js',
  'postular.html', 'postular.js', 'confianza.html', 'confianza.js', 'confianza.json',
];
if (config.DEMO) publicFiles.push('demo.html','demo.js');

await rm(dist, { recursive: true, force: true });
await mkdir(vendor, { recursive: true });
await Promise.all(publicFiles.map(file => copyFile(new URL(`../${file}`, import.meta.url), new URL(file, dist))));
const sdk = new URL('../node_modules/@supabase/supabase-js/', import.meta.url);
await Promise.all([
  copyFile(new URL('dist/umd/supabase.js', sdk), new URL('supabase.js', vendor)),
  copyFile(new URL('LICENSE', sdk), new URL('supabase-license.txt', vendor)),
  writeFile(new URL('runtime-config.js', dist), `window.A_PUNTO_CONFIG = ${JSON.stringify(config)};\n`),
]);
if (!config.URL || !config.KEY) console.warn('Configura SUPABASE_URL y SUPABASE_ANON_KEY para conectar la aplicación.');
