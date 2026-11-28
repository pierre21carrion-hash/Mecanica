import { existsSync } from 'node:fs';
import { loadEnvFile } from 'node:process';

// El entorno del proceso tiene prioridad. Vercel ya lo inyecta en compilación y ejecución.
for (const file of ['.env.local', '.env']) {
  if (existsSync(file)) loadEnvFile(file);
}
