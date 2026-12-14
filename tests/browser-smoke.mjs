import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { promisify } from 'node:util';
import { handleOrders } from '../api/orders.mjs';

// UI fixtures isolate Auth and Realtime. The optional PG environment exercises the guest order RPCs.
const { chromium }=await import(process.env.PLAYWRIGHT_MODULE || 'playwright');
const run=promisify(execFile);
const localPg=process.env.APUNTO_BROWSER_PG==='1';
const encode=value=>`convert_from(decode('${Buffer.from(String(value)).toString('hex')}','hex'),'UTF8')`;
const psql=async statement=>JSON.parse((await run('psql',['-XqAt','-v','ON_ERROR_STOP=1','-c',`set role anon; ${statement}`])).stdout.trim());
const person='11000000-0000-4000-8000-000000000001';
const provider='12000000-0000-4000-8000-000000000001';
const jobId='13000000-0000-4000-8000-000000000001';
const category={id:'plomeria',name:'Plomería',sector_group:'Hogar y mantenimiento',questions:[{key:'instalacion',label:'Lugar',type:'select',options:['Baño'],required:true},{key:'llave',label:'Paso de agua',type:'select',options:['Sí'],required:true,mode:'emergencia'}]};
const categoryRows=localPg ? await psql("select jsonb_agg(c) from (select * from public.categories where id='plomeria') c") : [category];
const service={id:'plo_emergencia',category_id:'plomeria',name:'Fuga activa de agua',description:'Atención urgente',mode:'emergencia',unit:'emergencia_base',base_price:30,extra_fee:8,price_ceiling:55,duration_minutes:60};
const booked={...service,id:'plo_instalacion',name:'Instalación de grifería',mode:'agendado',request_modes:['agendado'],unit:'fijo',extra_fee:0};
const zones=[{id:'carolina',name:'La Carolina',lat:-.18,lng:-78.48}];
const quote={base_amount:30,extra_amount:8,subtotal_amount:38,total_amount:38,platform_fee_pct:18,platform_fee_amount:6.84,provider_payout_amount:31.16};
const order={id:jobId,ref:'QT-BROWSER',service:booked.id,category_id:'plomeria',provider_id:provider,user_id:person,services:{name:booked.name},
  status:'confirmado',flow_status:'asignado',payment_status:'pendiente',created_at:new Date().toISOString(),request_mode:'agendado',address:'La Carolina',...quote};
const listing={id:provider,profile_id:person,name:'Equipo de prueba',category_id:'plomeria',secondary_category_ids:[],coverage:['carolina'],
  bio:'Servicio a domicilio',weekly_days:[1,2,3,4,5,6],opens_at:'08:00',closes_at:'18:30',status:'verificado',public_listing:true,online:true};

const env={SUPABASE_URL:'http://127.0.0.1:4712',SUPABASE_ANON_KEY:'sb_publishable_browser_fixture'};
const server=createServer(async (incoming,outgoing)=>{
  try {
    if (incoming.url==='/api/orders') {
      const result=await handleOrders(new Request('http://127.0.0.1:4711/api/orders',{method:'POST',headers:incoming.headers,body:incoming,duplex:'half'}),{
        env, fetcher:async (_,options)=>{
          const {p_payload}=JSON.parse(options.body);
          if (!localPg) return Response.json({ref:'QT-BROWSER',status:'nuevo',tracking_token:p_payload.request_id,...quote});
          return Response.json(await psql(`select public.market_create_order(${encode(JSON.stringify(p_payload))}::jsonb)`));
        },
      });
      outgoing.writeHead(result.status,Object.fromEntries(result.headers)); outgoing.end(Buffer.from(await result.arrayBuffer())); return;
    }
    const file=new URL(incoming.url,'http://127.0.0.1').pathname.slice(1) || 'index.html';
    assert.match(file,/^(vendor\/)?[a-z0-9-]+\.(html|js|css|jpg)$/);
    const mime={html:'text/html',js:'text/javascript',css:'text/css',jpg:'image/jpeg'}[file.split('.').at(-1)];
    outgoing.writeHead(200,{'Content-Type':mime}); outgoing.end(await readFile(new URL(`../dist/${file}`,import.meta.url)));
  } catch { outgoing.end(); }
});
await new Promise(resolve=>server.listen(4711,'127.0.0.1',resolve));
const browser=await chromium.launch({channel:process.env.BROWSER_CHANNEL || 'msedge',headless:true,args:['--no-sandbox']});
const exceptions=[];
const pages=[];

async function open(role,width,path) {
  const page=await browser.newPage({viewport:{width,height:960}}); pages.push(page);
  page.on('pageerror',error=>exceptions.push(error.message));
  await page.route('https://fonts.googleapis.com/**',route=>route.abort());
  await page.route('https://fonts.gstatic.com/**',route=>route.abort());
  await page.route('**/runtime-config.js',route=>route.fulfill({contentType:'text/javascript',body:`window.A_PUNTO_CONFIG=${JSON.stringify({URL:env.SUPABASE_URL,KEY:env.SUPABASE_ANON_KEY,DEMO:true})}`}));
  if (role) await page.addInitScript(({role,person})=>{
    const expires_at=Math.floor(Date.now()/1000)+3600;
    const user={id:person,aud:'authenticated',role:'authenticated',email:`${role}@example.test`};
    const access_token=`eyJhbGciOiJIUzI1NiJ9.${btoa(JSON.stringify({sub:person,exp:expires_at,role:'authenticated'})).replaceAll('=','')}.c2ln`;
    localStorage.setItem('sb-127-auth-token',JSON.stringify({access_token,refresh_token:'fixture',expires_at,token_type:'bearer',user}));
  },{role,person});
  await page.route('http://127.0.0.1:4712/**',async route=>{
    const url=new URL(route.request().url()), endpoint=url.pathname.split('/').at(-1);
    const payload=route.request().method()==='POST' ? route.request().postDataJSON() : {};
    const data={categories:categoryRows,services:[service,booked],service_zones:zones,providers:[listing],orders:[order],market_activity:[],provider_service_rates:[],
      profiles:{id:person,full_name:'Persona de prueba',role,phone:'0991234567'},market_queue:{items:[order],total:1},market_metrics:{orders:1,volume:38,commission:6.84},
      market_opportunities:[],market_audit_order:[],market_action:{state:'aceptado'},market_set_rate:34,market_my_rating:4.7,market_settings:{commission_pct:18,cancellation_hours:2,search_radius_km:20,offer_seconds:120,offer_batch:3,match_order:'distancia'},
      market_price_preview:quote,market_track_order:{ref:'QT-BROWSER',service_name:service.name,status:'nuevo',total_amount:38,timeline:[]}};
    if (localPg && endpoint==='market_price_preview') data[endpoint]=await psql(`select market_price_preview(${encode(payload.p_service_id)})`);
    if (localPg && endpoint==='market_track_order') data[endpoint]=await psql(`select market_track_order(${encode(payload.p_ref)},${encode(payload.p_token)}::uuid)`);
    await route.fulfill({json:data[endpoint] ?? [],headers:{'Access-Control-Allow-Origin':'*'}});
  });
  await page.goto(`http://127.0.0.1:4711/${path}`);
  return page;
}

try {
  const guest=await open(null,390,'');
  await guest.getByText('Selecciona un oficio para consultar sus servicios.').waitFor();
  await guest.getByRole('link',{name:'Ver servicios',exact:true}).click();
  assert.equal(await guest.evaluate(()=>document.activeElement.id),'servicios');
  await guest.getByRole('button',{name:'Comparar propuestas',exact:true}).click();
  assert(await guest.locator('[name=mode][value=cotizacion]').isChecked());
  await guest.getByRole('link',{name:'Cómo funciona',exact:true}).click();
  assert.equal(await guest.evaluate(()=>document.activeElement.id),'como-funciona');
  await guest.getByText('¿Puedo pedir asistencia sin cuenta?').click();
  await guest.getByText('Sí, para emergencias. Recibirás un enlace privado de seguimiento.').waitFor();
  await guest.getByRole('searchbox').fill('plomería');
  await guest.getByRole('button',{name:'Buscar',exact:true}).click();
  await guest.getByRole('heading',{name:'Resultados para plomería'}).waitFor();
  assert.equal(new URL(guest.url()).searchParams.get('buscar'),'plomería');
  await guest.reload();
  await guest.getByRole('button',{name:'Emergencia',exact:true}).click();
  await guest.getByRole('button',{name:'Continuar',exact:true}).click();
  await guest.locator('[name=q_instalacion]').selectOption('Baño');
  await guest.locator('[name=q_llave]').selectOption('Sí');
  await guest.getByRole('button',{name:'Continuar',exact:true}).click();
  await guest.locator('[name=zone]').selectOption('carolina');
  await guest.locator('[name=address]').fill('Dirección privada de prueba');
  await guest.locator('[name=name]').fill('Invitado de prueba');
  await guest.locator('[name=phone]').fill(`099${String(Date.now()).slice(-7)}`);
  await guest.getByRole('button',{name:'Revisar solicitud'}).click();
  await guest.getByText('Total al cliente').waitFor();
  await guest.getByRole('button',{name:'Solicitar asistencia',exact:true}).click();
  await guest.getByRole('heading',{name:'Recibimos tu solicitud'}).waitFor();
  await guest.getByRole('button',{name:'Ver seguimiento'}).click();
  await guest.getByRole('heading',{name:service.name,exact:true}).waitFor();
  assert.equal(await guest.getByText('Dirección privada de prueba').count(),0);
  const client=await open('client',1280,'workspace.html');
  await client.getByRole('button',{name:booked.name}).click();
  await client.getByRole('heading',{name:'Línea de tiempo'}).waitFor();
  const tech=await open('provider',390,'workspace.html');
  await tech.getByRole('button',{name:'Agenda',exact:true}).click();
  await tech.getByRole('heading',{name:'Calendario de reservas'}).waitFor();
  await tech.getByRole('button',{name:'Tarifas',exact:true}).click();
  await tech.getByRole('button',{name:'Guardar tarifa'}).click();
  await tech.getByText('Cambios guardados.').waitFor();
  const admin=await open('admin',1280,'admin.html');
  await admin.getByRole('button',{name:'Indicadores',exact:true}).click();
  await admin.getByText('Comisión estimada',{exact:true}).waitFor();
  await admin.getByRole('button',{name:'Políticas y comisiones'}).click();
  await admin.getByRole('heading',{name:'Reglas operativas'}).waitFor();
  const offline=await open(null,360,'');
  await offline.route('**/rest/v1/categories**',route=>route.fulfill({
    status:503,json:{code:'fixture_error'},headers:{'Access-Control-Allow-Origin':'*'},
  }));
  await offline.reload();
  await offline.getByText('Por ahora no podemos consultar los servicios.',{exact:true}).waitFor();
  assert.equal(await offline.locator('.customer-category:not(:disabled)').count(),5);
  await offline.getByRole('searchbox').fill('plom');
  await offline.getByRole('button',{name:'plomero',exact:true}).waitFor();
  await offline.getByRole('searchbox').fill('fuga');
  await offline.getByRole('button',{name:'Buscar',exact:true}).click();
  await offline.getByText('Por ahora no podemos comprobar qué servicios están disponibles.').waitFor();
  assert.equal(await offline.getByRole('searchbox').inputValue(),'fuga');
  for (const page of pages) assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  assert.deepEqual(exceptions,[]);
  console.log(`Edge: emergencia ${localPg ? 'con API y PostgreSQL real' : 'con fixture HTTP'}, cliente, profesional y operaciones en escritorio y móvil.`);
} finally { await browser.close(); server.close(); }
