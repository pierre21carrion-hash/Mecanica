import './local-env.mjs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { createClient } from '@supabase/supabase-js';

const local = url => ['localhost','127.0.0.1','[::1]'].includes(new URL(url).hostname);
const accounts = ['cliente','profesional','alterno','staff','admin'];
const password = 'A-Punto-demo-26!';

async function seed() {
  if (process.env.A_PUNTO_DEMO !== '1') throw new Error('Configura A_PUNTO_DEMO=1 para instalar la demo local.');
  let status;
  try { status=JSON.parse(execFileSync('supabase',['status','-o','json'],{stdio:['ignore','pipe','pipe'],encoding:'utf8'})); }
  catch { throw new Error('Inicia Supabase local y comprueba que la CLI esté disponible.'); }
  const { API_URL,DB_URL,SERVICE_ROLE_KEY,SECRET_KEY } = status;
  if (!API_URL || !DB_URL || !(SERVICE_ROLE_KEY || SECRET_KEY) || !local(API_URL) || !local(DB_URL)) {
    throw new Error('Se requiere la API y la base de un Supabase local.');
  }
  if (process.env.SUPABASE_URL && new URL(process.env.SUPABASE_URL).origin!==new URL(API_URL).origin) {
    throw new Error('SUPABASE_URL debe apuntar a la instancia local que muestra supabase status.');
  }
  const client=createClient(API_URL,SECRET_KEY || SERVICE_ROLE_KEY,{auth:{persistSession:false,autoRefreshToken:false}});
  const existing=new Set();
  for (let page=1;;page++) {
    const result=await client.auth.admin.listUsers({page,perPage:100});
    if (result.error) throw new Error('No se pudieron consultar las cuentas en Supabase local.');
    for (const user of result.data.users) existing.add(user.email);
    if (result.data.users.length<100) break;
  }
  for (const [index,account] of accounts.entries()) {
    const email=`${account}@a-punto.test`;
    if (existing.has(email)) continue;
    const {error}=await client.auth.admin.createUser({email,password,email_confirm:true,
      user_metadata:{full_name:`${account[0].toUpperCase()}${account.slice(1)} de demostración`,phone:`099000000${index+1}`}});
    if (error) throw new Error(`No se pudo crear la cuenta de demostración de ${account}.`);
  }
  try {
    execFileSync('psql',[DB_URL,'-Xq','-v','ON_ERROR_STOP=1','-f',fileURLToPath(new URL('../supabase/demo.sql',import.meta.url))],
      {stdio:['ignore','pipe','pipe']});
  } catch { throw new Error('No se aplicó el seed. Comprueba que las migraciones estén instaladas y que psql esté disponible.'); }
  console.log('Demo instalada. Abre /demo.html con npm run dev.');
}

seed().catch(error=>{ console.error(error.message); process.exitCode=1; });
