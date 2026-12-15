import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createInterface } from 'node:readline';
import { readFile, readdir } from 'node:fs/promises';

const { chromium } = await import(process.env.PLAYWRIGHT_MODULE || 'playwright');
const configuredWhatsApp = '593990000000';
const port = String(process.env.APUNTO_PUBLIC_TEST_PORT || 44317);
const base = `http://127.0.0.1:${port}`;
const server = spawn(process.execPath,['scripts/dev.mjs'],{
  env:{...process.env, PORT:port, SUPABASE_URL:' ', SUPABASE_ANON_KEY:' ', SUPPORT_WHATSAPP:' ', A_PUNTO_DEMO:'0', PILOT_SERVICE_IDS:' '},
  stdio:['ignore','pipe','inherit'],
});
const finished = once(server,'exit');
let browser;
try {
  const lines = createInterface({input:server.stdout});
  const ready = once(lines,'line').then(([line]) => assert.ok(line.includes(base),line));
  await Promise.race([ready,finished.then(([code]) => { throw new Error(`Server exited with ${code}`); })]);
  browser = await chromium.launch({channel:process.env.BROWSER_CHANNEL || 'msedge',headless:true});
  const page = await browser.newPage({viewport:{width:360,height:820}});
  await page.route('**/runtime-config.js',route=>route.fulfill({
    contentType:'text/javascript', body:`window.A_PUNTO_CONFIG = ${JSON.stringify({SUPPORT_WHATSAPP:configuredWhatsApp})};`,
  }));
  const scriptErrors = [];
  page.on('pageerror',error => scriptErrors.push(error.message));
  await page.route('https://fonts.googleapis.com/**', route => route.abort());
  await page.route('https://fonts.gstatic.com/**', route => route.abort());
  await page.goto(base);
  await page.getByRole('link',{name:'Condiciones y privacidad'}).click();
  await page.getByText('Algunas condiciones del servicio todavía están pendientes de publicación.').waitFor();
  await page.getByText('Un extra pendiente queda fuera del total.',{exact:false}).waitFor();
  await page.getByText('Aviso de privacidad y canal para ejercer derechos',{exact:false}).waitFor();
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth),360);
  assert.match(await page.getByRole('link',{name:'Consultar por WhatsApp'}).getAttribute('href'),new RegExp(configuredWhatsApp));

  const missing = await page.goto(`${base}/ruta/inexistente`);
  assert.equal(missing.status(),404);
  await page.getByRole('heading',{name:'No encontramos esta página'}).waitFor();
  await page.getByRole('link',{name:'Consultar por WhatsApp'}).waitFor();
  assert.match(await page.getByRole('link',{name:'Consultar por WhatsApp'}).getAttribute('href'),new RegExp(configuredWhatsApp));
  await page.getByRole('link',{name:'Volver al inicio'}).click();
  await page.getByRole('heading',{name:'Servicios a domicilio'}).waitFor();
  for (const button of ['Pedir asistencia urgente','Agendar servicio','Comparar propuestas','Buscar','Seguimiento','Mi cuenta']) {
    assert.equal(await page.getByRole('button',{name:button,exact:true}).first().isEnabled(),true,button);
  }
  await page.getByRole('link',{name:'Cómo funciona',exact:true}).click();
  assert.equal(await page.evaluate(() => document.activeElement.id),'como-funciona');
  await page.getByText('¿Qué hago si algo sale mal?',{exact:true}).click();
  assert.equal(await page.getByRole('link',{name:'condiciones del servicio',exact:true}).isVisible(),true);
  await page.getByText('¿Qué hago si algo sale mal?',{exact:true}).click();
  await page.getByRole('button',{name:'Mi cuenta',exact:true}).click();
  await page.getByText('Por ahora no podemos abrir el acceso a cuentas.',{exact:true}).waitFor();
  await page.getByRole('link',{name:'Mi espacio',exact:true}).click();
  await page.getByText('Por ahora no podemos abrir el acceso a cuentas.',{exact:true}).waitFor();
  await page.getByRole('link',{name:'Volver al inicio'}).click();
  await page.getByRole('button',{name:'Pedir asistencia urgente',exact:true}).click();
  await page.getByLabel('¿Qué necesitas resolver?').fill('Fuga de prueba aislada');
  await page.getByLabel('Sector de Quito').fill('Sector de prueba');
  await page.getByLabel('Horario que te sirve').fill('Por la tarde');
  await page.getByRole('button',{name:'Preparar mensaje'}).click();
  assert.match(await page.locator('#offline-help a').getAttribute('href'),/Fuga%20de%20prueba%20aislada/);
  assert.equal(await page.getByLabel('¿Qué necesitas resolver?').inputValue(),'Fuga de prueba aislada');
  assert.deepEqual(scriptErrors,[]);

  const distFiles = await readdir(new URL('../dist/',import.meta.url));
  assert.ok(distFiles.includes('confianza.json'));
  assert.equal(distFiles.some(name=>/^demo\.|^\.env|\.sql$|test/i.test(name)),false);
  const rawConfig = await readFile(new URL('../dist/runtime-config.js',import.meta.url),'utf8');
  const config = JSON.parse(rawConfig.replace(/^window\.A_PUNTO_CONFIG = /,'').trim().slice(0,-1));
  assert.equal(config.DEMO,false);
  assert.equal(config.URL,'');
  assert.equal(config.KEY,'');
  assert.equal(config.SUPPORT_WHATSAPP,'');
  console.log('Edge 360 px: confianza editable, datos pendientes visibles, 404 HTTP real, WhatsApp de prueba, urgencia sin conexión y build sin demo ni credenciales.');
} finally {
  await browser?.close();
  if (server.exitCode == null) server.kill();
  await finished;
}
