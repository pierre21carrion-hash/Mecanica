import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile, readdir } from 'node:fs/promises';
import { relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = new URL('../',import.meta.url);
const rootPath = fileURLToPath(root);
const paths = execFileSync('git',['ls-files','--cached','--others','--exclude-standard','-z'],{
  cwd:root,encoding:'utf8',
}).split('\0').filter(Boolean);
const built = await readdir(new URL('dist/',root),{recursive:true,withFileTypes:true});
for (const item of built) {
  if (item.isFile()) paths.push(relative(rootPath,resolve(item.parentPath,item.name)));
}
const patterns = [
  /-----BEGIN (?:[A-Z]+ )*PRIVATE KEY-----/,
  /\bsb_secret_[A-Za-z0-9_-]{24,}\b/,
  /\bsbp_[a-f0-9]{40,}\b/,
  /\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b/,
  /\b(?:AKIA|ASIA)[A-Z0-9]{16}\b/,
  /\bpostgres(?:ql)?:\/\/[^\s'"]+:([^@\s'"]+)@(?!(?:localhost|127\.0\.0\.1)(?=[:/]))/,
];
const flagged=[];
for (const path of new Set(paths)) {
  if (/\.(?:jpg|png|webp|gif|ico|woff2?)$/i.test(path)) continue;
  const source = await readFile(resolve(rootPath,path),'utf8');
  const privileged = [...source.matchAll(/\beyJ[A-Za-z0-9_-]{10,}\.(eyJ[A-Za-z0-9_-]{10,})\.[A-Za-z0-9_-]{10,}/g)].some(([,part]) => {
    try { return JSON.parse(Buffer.from(part,'base64url').toString()).role === 'service_role'; }
    catch { return false; }
  });
  if (privileged || patterns.some(pattern=>pattern.test(source))) flagged.push(path);
}
assert.deepEqual(flagged,[],'Archivos con patrones de credenciales sensibles');
console.log('Sin coincidencias de credenciales sensibles en código versionable y artefactos públicos.');
