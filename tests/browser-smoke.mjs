import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { promisify } from 'node:util';
import { handleOrders } from '../api/orders.mjs';
import catalog from '../catalog-search.js';

// UI fixtures isolate Auth and Realtime. The optional PG environment exercises the guest order RPCs.
const { chromium }=await import(process.env.PLAYWRIGHT_MODULE || 'playwright');
const run=promisify(execFile);
const localPg=process.env.APUNTO_BROWSER_PG==='1';
if (localPg && !['127.0.0.1','localhost','::1'].includes(process.env.PGHOST)) {
  throw new Error('APUNTO_BROWSER_PG requiere un PostgreSQL local desechable.');
}
const encode=value=>`convert_from(decode('${Buffer.from(String(value)).toString('hex')}','hex'),'UTF8')`;
const psql=async (statement,role='anon',subject=null)=>{
  assert.ok(['anon','authenticated','postgres'].includes(role));
  if (subject) assert.match(subject,/^[a-f0-9-]{36}$/);
  const settings=subject ? `set request.jwt.claim.sub = '${subject}';` : '';
  return JSON.parse((await run('psql',['-XqAt','-v','ON_ERROR_STOP=1','-c',`set role ${role}; ${settings} ${statement}`])).stdout.trim());
};
if (localPg) {
  const services = await psql('select jsonb_agg(s) from (select id,name,description,category_id from public.services where active) s');
  const categories = await psql('select jsonb_agg(c) from (select id,name from public.categories where active) c');
  const queries = ['plomería','plomero','fuga','se tapa el inodoro','desagüe tapado','llave dañada',
    'electricidad','electricista','cortocircuito','no hay luz','ducha eléctrica','tomacorriente',
    'limpieza','limpiar departamento','limpieza profunda','lavar carro','lavado de auto','detailing',
    'batería','no arranca','instalar televisor','repisa','luminaria','cortina'];
  for (const query of queries) {
    for (const text of [query,query.normalize('NFD').replace(/\p{M}/gu,'')]) {
      const { matches, related } = catalog.search(text,services,categories);
      if (['ducha eléctrica','instalar televisor','cortina'].includes(query)) {
        assert.equal(matches.length,0,text); assert.ok(related.length,text);
      } else assert.ok(matches.length,text);
    }
  }
  console.log('Catálogo PostgreSQL local: 24 consultas comprobadas con y sin tildes.');
}
const person='11000000-0000-4000-8000-000000000001';
const provider='12000000-0000-4000-8000-000000000001';
const jobId='13000000-0000-4000-8000-000000000001';
const category={id:'plomeria',name:'Plomería',sector_group:'Hogar y mantenimiento',questions:[{key:'instalacion',label:'Lugar',type:'select',options:['Baño'],required:true},{key:'llave',label:'Paso de agua',type:'select',options:['Sí'],required:true,mode:'emergencia'}]};
const categoryRows=localPg ? await psql("select jsonb_agg(c) from (select * from public.categories where id='plomeria') c") : [category];
const cleaning = {id:'limpieza',name:'Limpieza',questions:[{key:'alcance',label:'Tamaño del inmueble y áreas prioritarias',type:'text',required:true}]};
const service={id:'plo_emergencia',category_id:'plomeria',name:'Fuga activa de agua',description:'Atención urgente',mode:'emergencia',unit:'emergencia_base',base_price:30,extra_fee:8,price_ceiling:55,duration_minutes:60};
const booked={...service,id:'plo_instalacion',name:'Instalación de grifería',mode:'agendado',request_modes:['agendado'],unit:'fijo',extra_fee:0,
  active:true,included_work:'Instalación de una llave\nPrueba de fugas',excluded_work:'Compra de la grifería'};
const estimate={...booked,id:'limpieza-3',category_id:'limpieza',name:'Limpieza posterior a mudanza',request_modes:['cotizacion']};
const appointment=new Date(Date.now()+3*86400000).toISOString().slice(0,10);
const submitted = new Map();
const guestExtras = new Map();
const applications = [];
const authCalls = [];
const applicationKey = '14000000-0000-4000-8000-000000000001';
const zones=[{id:'carolina',name:'La Carolina',lat:-.18,lng:-78.48}];
const quote={base_amount:30,extra_amount:8,subtotal_amount:38,total_amount:38,platform_fee_pct:18,platform_fee_amount:6.84,provider_payout_amount:31.16};
const order={id:jobId,ref:'QT-BROWSER',service:booked.id,category_id:'plomeria',provider_id:provider,user_id:person,services:{name:booked.name},
  status:'confirmado',flow_status:'asignado',payment_status:'pendiente',created_at:new Date().toISOString(),updated_at:new Date().toISOString(),
  scheduled_at:`${appointment}T13:00:00Z`,scheduled_end_at:`${appointment}T14:00:00Z`,request_mode:'agendado',address:'La Carolina',...quote};
const listing={id:provider,profile_id:person,name:'Equipo de prueba',category_id:'plomeria',secondary_category_ids:[],coverage:['carolina'],
  bio:'Servicio a domicilio',weekly_days:[1,2,3,4,5,6],opens_at:'08:00',closes_at:'18:30',status:'verificado',public_listing:true,online:true,
  city:'Quito',zone:'La Carolina',base_rate:30,avatar:'https://example.test/foto.jpg',experience_years:7,
  public_references:'Referencia autorizada de prueba',service_ids:[booked.id],rating:4.5,review_count:2,
  reviews:[{rating:5,detail:'Llegó a tiempo y explicó el trabajo.'}]};
let examplesCleared = false;
const customerReviews=[];

const env={SUPABASE_URL:'http://127.0.0.1:4712',SUPABASE_ANON_KEY:'sb_publishable_browser_fixture'};
const server=createServer(async (incoming,outgoing)=>{
  try {
    if (incoming.url==='/api/orders') {
      const result=await handleOrders(new Request('http://127.0.0.1:4711/api/orders',{method:'POST',headers:incoming.headers,body:incoming,duplex:'half'}),{
        env, fetcher:async (_,options)=>{
          const {p_payload,p_contact_window,p_image_base64}=JSON.parse(options.body);
          if (!localPg) {
            const result={ref:`QT-BROWSER-${submitted.size+1}`,status:'nuevo',tracking_token:p_payload.request_id,photo_attached:Boolean(p_image_base64),...quote};
            submitted.set(result.ref,{result,input:p_payload});
            return Response.json(result);
          }
          const optional = value => value == null ? 'null' : encode(value);
          return Response.json(await psql(`select public.market_submit_intake(${encode(JSON.stringify(p_payload))}::jsonb,${optional(p_contact_window)},${optional(p_image_base64)})`));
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

async function open(role,width,path,whatsapp='593990000000',examples=false) {
  const page=await browser.newPage({viewport:{width,height:960}}); pages.push(page);
  page.setDefaultTimeout(12000);
  page.on('pageerror',error=>exceptions.push(error.message));
  await page.route('https://fonts.googleapis.com/**',route=>route.abort());
  await page.route('https://fonts.gstatic.com/**',route=>route.abort());
  await page.route('https://example.test/**',route=>route.abort());
  await page.route('**/runtime-config.js',route=>route.fulfill({contentType:'text/javascript',body:`window.A_PUNTO_CONFIG=${JSON.stringify({URL:env.SUPABASE_URL,KEY:env.SUPABASE_ANON_KEY,DEMO:true,SUPPORT_WHATSAPP:whatsapp,CATALOG_EXAMPLES:examples})}`}));
  if (role) await page.addInitScript(({role,person})=>{
    const expires_at=Math.floor(Date.now()/1000)+3600;
    const user={id:person,aud:'authenticated',role:'authenticated',email:`${role}@example.test`};
    const access_token=`eyJhbGciOiJIUzI1NiJ9.${btoa(JSON.stringify({sub:person,exp:expires_at,role:'authenticated'})).replaceAll('=','')}.c2ln`;
    localStorage.setItem('sb-127-auth-token',JSON.stringify({access_token,refresh_token:'fixture',expires_at,token_type:'bearer',user}));
  },{role,person});
  await page.route('http://127.0.0.1:4712/**',async route=>{
    const url=new URL(route.request().url()), endpoint=url.pathname.split('/').at(-1);
    const payload=['POST','PATCH'].includes(route.request().method()) ? route.request().postDataJSON() : {};
    const user = { id:person,email:'account@example.test',aud:'authenticated',role:'authenticated' };
    const authToken = `eyJhbGciOiJIUzI1NiJ9.${Buffer.from(JSON.stringify({sub:person,exp:Math.floor(Date.now()/1000)+3600,role:'authenticated'})).toString('base64url')}.c2ln`;
    const data={categories:[...categoryRows,cleaning],services:[service,booked,estimate],service_zones:zones,providers:[listing],orders:[order],market_activity:customerReviews,provider_service_rates:[],
      profiles:{id:person,full_name:'Persona de prueba',role:role || 'client',phone:'0991234567'},market_queue:{items:[order],total:1},market_metrics:{orders:1,volume:38,commission:6.84},
      market_opportunities:[],market_audit_order:[],market_action:{state:'aceptado'},market_set_rate:34,market_my_rating:4.7,market_settings:{commission_pct:18,cancellation_hours:2,search_radius_km:20,offer_seconds:120,offer_batch:3,match_order:'distancia'},
      market_price_preview:quote,market_available_slots:[{slot_at:`${appointment}T13:00:00Z`,available:true}]};
    if (endpoint==='market_service_directory') {
      data[endpoint]=listing.public_listing && listing.service_ids.includes(payload.p_service_id) ? [listing] : [];
    }
    if (endpoint==='market_directory') {
      data[endpoint]=listing.public_listing && payload.p_provider===listing.id ? [listing] : [];
    }
    if (endpoint==='market_example_workers') throw new Error('The public category must not request fictional profiles');
    if (endpoint==='market_group_directory') {
      data[endpoint]=listing.public_listing && payload.p_categories?.includes(listing.category_id) ? [listing] : [];
    }
    if (endpoint==='market_action' && payload.p_action==='resena') {
      assert.equal(role,'client');
      assert.equal(payload.p_key,order.id);
      assert.equal(payload.p_payload.amount,5);
      customerReviews.push({id:jobId,order_id:order.id,owner_id:person,kind:'resena',state:'pendiente',amount:5});
    }
    if (endpoint==='market_clear_worker_cards') {
      assert.equal(role,'admin');
      assert.equal(payload.p_confirmation,'BORRAR FICHAS');
      examplesCleared=true;
      listing.public_listing=false;
      data[endpoint]={profiles_cleared:1,examples_deleted:1};
    }
    if (endpoint==='providers' && route.request().method()==='PATCH') {
      assert.equal(role,'admin');
      assert.equal(url.searchParams.get('id'),`eq.${listing.id}`);
      assert.equal(Object.hasOwn(payload,'rating'),false);
      Object.assign(listing,payload);
      data[endpoint]=listing;
    }
    if (url.pathname.startsWith('/auth/')) {
      authCalls.push({endpoint,method:route.request().method(),redirect:url.searchParams.get('redirect_to'),
        passwordChanged:endpoint==='user' && route.request().method()==='PUT'});
      if (endpoint==='signup' || endpoint==='user') data[endpoint]=user;
      if (endpoint==='token') data[endpoint]={user,access_token:authToken,refresh_token:'fixture',expires_in:3600,token_type:'bearer'};
      if (endpoint==='recover') data[endpoint]={};
    }
    if (endpoint==='market_apply_professional') {
      assert.equal(payload.p_details.accepted_rules,true);
      applications.push({...payload.p_details,id:applicationKey,state:'pendiente',created_at:new Date().toISOString(),
        categories:{name:'Plomería'},service_zones:{name:'La Carolina'}});
      data[endpoint]={received:true};
    }
    if (endpoint==='professional_applications') {
      data[endpoint]=role==='admin' ? applications.filter(item=>
        url.searchParams.get('state')==='eq.pendiente' ? item.state==='pendiente' : item.state!=='pendiente') : [];
    }
    if (endpoint==='market_review_application') {
      assert.equal(role,'admin');
      const item=applications.find(entry=>entry.id===payload.p_application_id);
      Object.assign(item,{state:payload.p_state,review_note:payload.p_note});
      data[endpoint]=null;
    }
    if (endpoint==='market_schedule_visit') {
      assert.equal(role,'admin');
      assert.equal(payload.p_order_id,order.id);
      assert.equal(payload.p_updated_at,order.updated_at);
      order.scheduled_at=new Date(payload.p_start).toISOString();
      order.scheduled_end_at=new Date(Date.parse(payload.p_start)+3600000).toISOString();
      order.updated_at=new Date().toISOString();
      data[endpoint]=null;
    }
    if (endpoint==='market_track_order') {
      const saved=submitted.get(payload.p_ref);
      const extra=guestExtras.get(payload.p_ref);
      data[endpoint]=saved?.result.tracking_token===payload.p_token ? {
        ref:payload.p_ref,service_name:[service,booked,estimate].find(item=>item.id===saved.input.service_id).name,
        status:'nuevo',total_amount:extra?.state==='aceptado' ? 46 : 38,price_pending:saved.input.request_mode==='cotizacion',timeline:[],
        pending_extras:extra?.state==='pendiente' ? [{id:extra.id,title:'Válvula de prueba',detail:'Material requerido de prueba',amount:8,has_photo:true}] : [],
      } : null;
    }
    if (['market_read_extra_photo','market_resolve_guest_extra'].includes(endpoint)) {
      const extra=guestExtras.get(payload.p_ref);
      const saved=submitted.get(payload.p_ref);
      assert.equal(extra?.id,payload.p_extra_id);
      if (localPg) {
        const args=[encode(payload.p_ref),`${encode(payload.p_token)}::uuid`,`${encode(payload.p_extra_id)}::uuid`];
        data[endpoint]=endpoint==='market_read_extra_photo'
          ? await psql(`select to_json(public.market_read_extra_photo(${args[2]},${args[0]},${args[1]}))`)
          : await psql(`select public.market_resolve_guest_extra(${args.join(',')},${Number(payload.p_amount)},${encode(payload.p_decision)})`);
      } else {
        assert.equal(saved?.result.tracking_token,payload.p_token);
        if (endpoint==='market_read_extra_photo') data[endpoint]=extra.image;
        else {
          assert.equal(payload.p_amount,8);
          extra.state=payload.p_decision;
          data[endpoint]={state:extra.state,total_amount:extra.state==='aceptado' ? 46 : 38};
        }
      }
    }
    if (localPg && endpoint==='market_price_preview') data[endpoint]=await psql(`select market_price_preview(${encode(payload.p_service_id)})`);
    if (localPg && endpoint==='market_track_order') data[endpoint]=await psql(`select coalesce(market_track_order(${encode(payload.p_ref)},${encode(payload.p_token)}::uuid),'null'::jsonb)`);
    if (localPg && endpoint==='market_available_slots') data[endpoint]=await psql(`select coalesce(jsonb_agg(s),'[]') from public.market_available_slots(${encode(payload.p_service_id)},${encode(payload.p_date)}::date,${encode(payload.p_zone)},null) s`);
    await route.fulfill({json:Object.hasOwn(data,endpoint) ? data[endpoint] : [],headers:{'Access-Control-Allow-Origin':'*'}});
  });
  await page.goto(`http://127.0.0.1:4711/${path}`);
  return page;
}

try {
  const guest=await open(null,390,'','');
  await guest.getByRole('link',{name:/Electricidad pequeña/}).waitFor();
  await guest.getByRole('link',{name:'Ver servicios',exact:true}).click();
  assert.equal(await guest.evaluate(()=>document.activeElement.id),'servicios');
  await guest.getByRole('button',{name:'Comparar propuestas',exact:true}).click();
  assert(await guest.locator('[name=mode][value=cotizacion]').isChecked());
  await guest.getByRole('link',{name:'Cómo funciona',exact:true}).click();
  assert.equal(await guest.evaluate(()=>document.activeElement.id),'como-funciona');
  await guest.getByText('¿Puedo pedir asistencia sin cuenta?').click();
  await guest.getByText('Sí. Puedes pedir una urgencia, agendar o solicitar una cotización.',{exact:false}).waitFor();
  await guest.getByRole('searchbox').fill('plomería');
  await guest.getByRole('button',{name:'Buscar',exact:true}).click();
  await guest.getByRole('heading',{name:'Resultados para plomería'}).waitFor();
  assert.equal(new URL(guest.url()).searchParams.get('buscar'),'plomería');
  await guest.reload();
  await guest.getByRole('link',{name:/Plomería pequeña/}).click();
  await guest.getByRole('heading',{name:'Plomería pequeña',exact:true}).waitFor();
  await guest.getByRole('link',{name:'Todos los servicios',exact:true}).click();
  await guest.getByRole('button',{name:'Pedir asistencia urgente',exact:true}).click();
  await guest.getByLabel('Oficio',{exact:true}).selectOption('plomeria');
  await guest.getByRole('button',{name:'Continuar',exact:true}).click();
  await guest.locator('[name=q_instalacion]').selectOption('Baño');
  await guest.locator('[name=q_llave]').selectOption('Sí');
  await guest.getByRole('button',{name:'Continuar',exact:true}).click();
  await guest.locator('[name=zone]').selectOption('carolina');
  await guest.locator('[name=contact_window]').selectOption('manana');
  await guest.locator('[name=address]').fill('Dirección privada de prueba');
  await guest.locator('[name=name]').fill('Invitado de prueba');
  await guest.locator('[name=phone]').fill(`099${String(Date.now()).slice(-7)}`);
  await guest.getByRole('button',{name:'Revisar solicitud'}).click();
  await guest.getByText('Total al cliente').waitFor();
  await guest.getByRole('button',{name:'Solicitar asistencia',exact:true}).click();
  await guest.getByRole('heading',{name:'Recibimos tu solicitud'}).waitFor();
  const guestRef=await guest.locator('.customer-ref strong').innerText();
  await guest.getByRole('button',{name:'Ver seguimiento'}).click();
  await guest.getByRole('heading',{name:service.name,exact:true}).waitFor();
  assert.equal(await guest.getByText('Dirección privada de prueba').count(),0);
  const image=await guest.evaluate(()=>{
    const canvas=document.createElement('canvas');
    const ctx=canvas.getContext('2d');ctx.fillStyle='#133040';ctx.fillRect(0,0,canvas.width,canvas.height);
    return canvas.toDataURL('image/jpeg').split(',')[1];
  });
  for (const decision of ['rechazado','aceptado']) {
    let id='15000000-0000-4000-8000-000000000001';
    if (localPg) {
      const owner=await psql(`select to_json(p.profile_id) from public.providers p join public.profiles u on u.id=p.profile_id
        where p.category_id='plomeria' and u.role='provider' and not p.is_demo order by p.id limit 1`,'postgres');
      const orderId=await psql(`update public.orders o set provider_id=(select id from public.providers where profile_id=${encode(owner)}::uuid),
        flow_status='en_progreso',status='en_proceso' where ref=${encode(guestRef)} returning to_json(o.id)`,'postgres');
      id=await psql(`select to_json(public.market_propose_photo_extra(${encode(orderId)}::uuid,gen_random_uuid(),'Válvula de prueba',
        'Material requerido de prueba',8,${encode(image)}))`,'authenticated',owner);
    }
    guestExtras.set(guestRef,{id,image,state:'pendiente'});
    await guest.getByRole('button',{name:'Consultar estado'}).click();
    const approve=guest.getByRole('button',{name:/^Aprobar .*8/});
    await approve.waitFor();
    assert.equal(await approve.isEnabled(),false);
    await guest.getByRole('button',{name:'Ver foto del extra'}).click();
    await guest.getByRole('img',{name:'Foto del extra propuesto'}).waitFor();
    const button=decision==='rechazado' ? guest.getByRole('button',{name:'Rechazar extra'}) : approve;
    await button.click();
    await guest.getByText(decision==='rechazado' ? 'Extra rechazado. El total no cambió.' : 'Extra aprobado.',{exact:true}).waitFor();
  }
  await guest.getByLabel('Clave privada').fill('aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa');
  await guest.getByRole('button',{name:'Consultar estado'}).click();
  await guest.getByText('Revisa la referencia y la clave de seguimiento.').waitFor();
  assert.equal(await guest.getByRole('heading',{name:service.name,exact:true}).count(),0);

  async function submitGuest(mode) {
    const page=await open(null,390,'');
    await page.getByRole('link',{name:/Electricidad pequeña/}).waitFor();
    await page.getByRole('button',{name:mode==='agendado' ? 'Agendar servicio' : 'Comparar propuestas',exact:true}).first().click();
    if (mode==='agendado') await page.locator('[name=category]').selectOption('plomeria');
    else await page.locator('[name=category]').selectOption('limpieza');
    await page.getByRole('button',{name:'Continuar',exact:true}).click();
    if (mode==='agendado') await page.locator('[name=q_instalacion]').selectOption('Baño');
    else {
      await page.locator('[name=q_alcance]').fill('Dos habitaciones');
      await page.locator('[name=notes]').fill('Limpieza posterior a una mudanza');
      assert.equal(await page.locator('[name=photo]').evaluate(input=>input.validity.valueMissing),true);
      const png=await page.evaluate(()=>document.createElement('canvas').toDataURL().split(',')[1]);
      await page.locator('[name=photo]').setInputFiles({
        name:'EJEMPLO-SOLO-DESARROLLO.png',mimeType:'image/png',buffer:Buffer.from(png,'base64'),
      });
    }
    await page.getByRole('button',{name:'Continuar',exact:true}).click();
    await page.locator('[name=zone]').selectOption('carolina');
    await page.locator('[name=address]').fill('Dirección privada de prueba');
    await page.locator('[name=name]').fill('Invitado de prueba');
    await page.locator('[name=phone]').fill(mode==='agendado' ? '0999900001' : '0999900002');
    if (mode==='agendado') {
      const day=localPg ? await psql("select to_json(min(slot_at at time zone 'America/Guayaquil')::date::text) from generate_series(1,7) g cross join lateral public.market_available_slots('plo_instalacion',(now() at time zone 'America/Guayaquil')::date+g,'carolina',null) where available") : appointment;
      await page.locator('[name=date]').fill(day);
      await page.locator('[name=slot]:not(:disabled)').first().check();
    } else await page.locator('[name=contact_window]').selectOption('tarde');
    await page.getByRole('button',{name:'Revisar solicitud'}).click();
    if (mode==='cotizacion') await page.getByText('Precio por confirmar.',{exact:false}).waitFor();
    else await page.getByText('Total al cliente').waitFor();
    await page.getByRole('button',{name:'Enviar solicitud',exact:true}).click();
    await page.getByRole('heading',{name:'Recibimos tu solicitud'}).waitFor();
    if (mode==='cotizacion') await page.getByText('Foto recibida por el equipo de A Punto.').waitFor();
    await page.getByRole('button',{name:'Ver seguimiento'}).click();
    await page.getByRole('heading',{name:mode==='agendado' ? booked.name : estimate.name,exact:true}).waitFor();
  }
  await submitGuest('agendado');
  await submitGuest('cotizacion');
  const account=await open(null,390,'workspace.html');
  await account.getByRole('button',{name:'Crear cuenta',exact:true}).click();
  await account.getByLabel('Nombre completo').fill('Cuenta de prueba');
  await account.getByLabel('Teléfono / WhatsApp').fill('0998765432');
  await account.getByLabel('Correo').fill('account@example.test');
  await account.getByLabel('Contraseña',{exact:true}).fill('ejemplo-1234');
  await account.getByRole('button',{name:'Crear cuenta',exact:true}).click();
  await account.getByText('Revisa tu correo para confirmar la cuenta.',{exact:false}).waitFor();
  await account.getByRole('button',{name:'Volver a iniciar sesión'}).click();
  await account.getByRole('button',{name:'Olvidé mi contraseña'}).click();
  await account.getByLabel('Correo').fill('account@example.test');
  await account.getByRole('button',{name:'Enviar enlace'}).click();
  await account.getByText('Si hay una cuenta con ese correo, recibirás un enlace',{exact:false}).waitFor();
  assert.equal(new URL(authCalls.find(call=>call.endpoint==='recover').redirect).pathname,'/restablecer.html');
  await account.getByRole('button',{name:'Volver a iniciar sesión'}).click();
  await account.getByLabel('Correo').fill('account@example.test');
  await account.getByLabel('Contraseña',{exact:true}).fill('ejemplo-1234');
  await account.getByRole('button',{name:'Entrar',exact:true}).click();
  await account.getByRole('heading',{name:'Mis pedidos'}).waitFor();

  const token = `eyJhbGciOiJIUzI1NiJ9.${Buffer.from(JSON.stringify({sub:person,exp:Math.floor(Date.now()/1000)+3600,role:'authenticated'})).toString('base64url')}.c2ln`;
  const recovery=await open(null,390,`restablecer.html#access_token=${token}&refresh_token=fixture&expires_in=3600&token_type=bearer&type=recovery`);
  await recovery.getByLabel('Contraseña nueva').fill('ejemplo-distinto');
  await recovery.getByLabel('Confirma la contraseña').fill('ejemplo-no-coincide');
  await recovery.getByRole('button',{name:'Guardar contraseña'}).click();
  await recovery.getByText('Las contraseñas no coinciden.').waitFor();
  await recovery.getByLabel('Confirma la contraseña').fill('ejemplo-distinto');
  await recovery.getByRole('button',{name:'Guardar contraseña'}).click();
  await recovery.getByText('Contraseña actualizada.',{exact:false}).waitFor();
  assert.equal(recovery.url().includes('access_token'),false);
  assert.equal(await recovery.evaluate(()=>Boolean(localStorage.getItem('sb-127-auth-token'))),false);
  assert.equal(authCalls.filter(call=>call.passwordChanged).length,1);

  const applicant=await open(null,360,'');
  await applicant.getByRole('link',{name:'Postular como profesional'}).click();
  await applicant.getByLabel('Nombre',{exact:true}).fill('Postulante de prueba');
  await applicant.getByLabel('Teléfono móvil',{exact:true}).fill('0998675301');
  await applicant.getByLabel('Oficio',{exact:true}).selectOption('plomeria');
  await applicant.getByLabel('Sector principal',{exact:true}).selectOption('carolina');
  await applicant.getByLabel('Experiencia',{exact:true}).fill('Experiencia de prueba en reparaciones');
  await applicant.getByLabel('Servicios que realizas').fill('Reparación de grifos');
  await applicant.getByLabel('Precios de visita o trabajos comunes en dólares').fill('Importes de prueba');
  await applicant.getByLabel('Días y horarios en los que trabajas').fill('Martes por la tarde');
  await applicant.getByLabel('Factura o registro tributario').selectOption('ruc');
  await applicant.getByLabel('Referencias',{exact:true}).fill('Referencia ficticia para pruebas');
  assert.equal(await applicant.getByLabel('Acepto estas reglas.').evaluate(input=>input.validity.valueMissing),true);
  await applicant.getByLabel('Acepto estas reglas.').check();
  await applicant.getByRole('button',{name:'Enviar postulación'}).click();
  await applicant.getByText('Recibimos tu envío.',{exact:false}).waitFor();
  assert.equal(applications[0].state,'pendiente');
  const client=await open('client',1280,'workspace.html');
  await client.getByRole('button',{name:booked.name}).click();
  await client.getByRole('heading',{name:'Línea de tiempo'}).waitFor();
  const tech=await open('provider',390,'workspace.html');
  await tech.getByRole('button',{name:'Agenda',exact:true}).click();
  await tech.getByRole('heading',{name:'Calendario de reservas'}).waitFor();
  await tech.getByRole('button',{name:'Tarifas',exact:true}).click();
  await tech.getByRole('button',{name:'Guardar tarifa'}).click();
  await tech.getByText('Cambios guardados.').waitFor();
  const admin=await open('admin',390,'admin.html','');
  await admin.getByRole('button',{name:'Profesionales',exact:true}).click();
  await admin.getByRole('button',{name:/Equipo de prueba/}).click();
  await admin.getByLabel('Biografía',{exact:true}).fill('Experiencia en instalaciones de grifería.');
  await admin.getByLabel('Años de experiencia',{exact:true}).fill('8');
  await admin.getByLabel('Dónde y en qué ha trabajado',{exact:true}).fill('Mantenimiento de viviendas y comercios.');
  await admin.getByLabel('Referencias públicas (una por línea)',{exact:true}).fill('Referencia publicada con permiso.');
  assert.equal(await admin.getByLabel('Instalación de grifería',{exact:true}).isChecked(),true);
  await admin.getByRole('button',{name:'Guardar profesional'}).click();
  await admin.getByText('Cambios guardados en Equipo de prueba.').waitFor();

  const detail=await open(null,360,'?categoria=plomeria','',true);
  await detail.getByRole('heading',{name:'Plomería pequeña',exact:true}).waitFor();
  await detail.getByRole('heading',{name:'Capacidades del oficio'}).waitFor();
  await detail.getByText(/registran 8 años/).waitFor();
  await detail.getByRole('link',{name:'Ver profesionales',exact:true}).click();
  assert.equal(await detail.evaluate(()=>document.activeElement.id),'profesionales');
  assert.equal(await detail.getByRole('heading',{name:booked.name,exact:true}).count(),0);
  assert.equal(await detail.getByText('EJEMPLO – DESARROLLO',{exact:false}).count(),0);
  await detail.getByText('Referencia publicada con permiso.',{exact:true}).waitFor();
  await detail.getByText(/8 años de experiencia · 4[,\.]5\/5 · 2 reseñas/).waitFor();
  assert.equal(await detail.getByRole('img',{name:'Foto de Equipo de prueba'}).getAttribute('src'),listing.avatar);
  await detail.getByRole('link',{name:'Ver perfil de Equipo de prueba'}).click();
  await detail.getByRole('heading',{name:'Equipo de prueba',exact:true}).waitFor();
  await detail.getByText('Experiencia en instalaciones de grifería.',{exact:true}).waitFor();
  await detail.getByText('Mantenimiento de viviendas y comercios.',{exact:true}).waitFor();
  await detail.getByText('Llegó a tiempo y explicó el trabajo.',{exact:true}).waitFor();
  await detail.reload();
  await detail.getByRole('heading',{name:'Equipo de prueba',exact:true}).waitFor();
  await detail.getByRole('link',{name:'Volver a Plomería pequeña'}).click();
  await detail.getByRole('heading',{name:'Plomería pequeña',exact:true}).waitFor();
  assert.equal(new URL(detail.url()).hash,'#profesionales');
  await detail.getByRole('link',{name:'Ver perfil de Equipo de prueba'}).click();
  await detail.getByRole('link',{name:'Agendar visita',exact:true}).click();
  await detail.getByRole('heading',{name:'Agendar con Equipo de prueba',exact:true}).waitFor();
  await detail.getByRole('button',{name:'Continuar',exact:true}).click();
  await detail.getByRole('heading',{name:'Cuéntanos qué necesitas',exact:true}).waitFor();

  await admin.getByRole('button',{name:'Agenda',exact:true}).click();
  await admin.getByRole('heading',{name:'Agenda de visitas'}).waitFor();
  await admin.getByLabel('Profesional',{exact:true}).selectOption(provider);
  await admin.getByRole('button',{name:/08:00.*Instalación de grifería/}).click();
  await admin.getByRole('heading',{name:'Reprogramar visita'}).waitFor();
  await admin.locator('#ops-appointment').getByLabel('Hora',{exact:true}).selectOption('09:30');
  await admin.getByRole('button',{name:'Guardar cita'}).click();
  await admin.getByText('Cita guardada.',{exact:true}).waitFor();
  await admin.getByRole('button',{name:'Agenda',exact:true}).click();
  await admin.getByRole('button',{name:/09:30.*Instalación de grifería/}).waitFor();
  await admin.getByRole('button',{name:'Indicadores',exact:true}).click();
  await admin.getByText('Comisión estimada',{exact:true}).waitFor();
  await admin.getByRole('button',{name:'Políticas y comisiones'}).click();
  await admin.getByRole('heading',{name:'Reglas operativas'}).waitFor();
  await admin.getByRole('button',{name:'Postulaciones',exact:true}).click();
  await admin.getByText('Postulante de prueba · Pendiente de revisión').click();
  await admin.getByLabel('Decisión').selectOption('aprobado');
  await admin.getByRole('button',{name:'Guardar revisión'}).click();
  await admin.getByText('Postulante de prueba · Revisión aprobada').waitFor();
  const staff=await open('staff',390,'admin.html');
  await staff.getByRole('heading',{name:'Operaciones'}).waitFor();
  assert.equal(await staff.getByRole('button',{name:'Postulaciones',exact:true}).count(),0);
  const nonAdmin=await open('client',390,'admin.html');
  await nonAdmin.getByRole('heading',{name:'Acceso restringido'}).waitFor();
  const offline=await open(null,360,'');
  await offline.route('**/rest/v1/categories**',route=>route.fulfill({
    status:503,json:{code:'fixture_error'},headers:{'Access-Control-Allow-Origin':'*'},
  }));
  await offline.reload();
  assert.equal(await offline.locator('.customer-category:not(:disabled)').count(),5);
  await offline.getByRole('searchbox').fill('plom');
  await offline.getByRole('button',{name:'plomero',exact:true}).waitFor();
  await offline.getByRole('searchbox').fill('fuga');
  await offline.getByRole('button',{name:'Buscar',exact:true}).click();
  await offline.getByText('Por ahora no podemos comprobar qué servicios están disponibles.').waitFor();
  assert.equal(await offline.getByRole('searchbox').inputValue(),'fuga');
  await offline.getByRole('button',{name:'Inicio',exact:true}).click();
  await offline.getByRole('button',{name:'Pedir asistencia urgente',exact:true}).click();
  await offline.getByLabel('¿Qué necesitas resolver?').fill('Fuga de prueba');
  await offline.getByLabel('Sector de Quito').fill('La Carolina');
  await offline.getByLabel('Horario que te sirve').fill('Por la tarde');
  await offline.getByRole('button',{name:'Preparar mensaje'}).click();
  assert.match(await offline.locator('#offline-help a').getAttribute('href'),/Fuga%20de%20prueba/);
  assert.equal(await offline.getByLabel('¿Qué necesitas resolver?').inputValue(),'Fuga de prueba');
  await offline.getByRole('button',{name:'Reintentar solicitud'}).click();
  await offline.getByText('El servicio sigue sin estar disponible. Tus datos se conservan en este formulario.').waitFor();
  assert.equal(await offline.getByLabel('¿Qué necesitas resolver?').inputValue(),'Fuga de prueba');
  const empty=await open(null,360,'?categoria=electricidad','');
  await empty.getByText('Todavía no hay profesionales publicados para este servicio.').waitFor();
  assert.equal(await empty.getByRole('link',{name:'Explorar otros servicios',exact:true}).isVisible(),true);
  order.status='completado';
  order.payment_status='pagado_al_profesional';
  const review=await open('client',390,`workspace.html?pedido=${order.id}`,'');
  await review.getByRole('button',{name:'Enviar reseña',exact:true}).waitFor();
  assert.equal(await review.evaluate(()=>document.activeElement.name),'amount');
  await review.getByLabel('Calificación',{exact:true}).selectOption('5');
  await review.getByLabel('Comentario (opcional)',{exact:true}).fill('Llegó a tiempo.');
  await review.getByRole('button',{name:'Enviar reseña',exact:true}).click();
  await review.getByText('Ya enviaste una reseña por este trabajo.').waitFor();
  await admin.getByRole('button',{name:'Profesionales',exact:true}).click();
  admin.once('dialog',dialog=>dialog.dismiss());
  await admin.getByRole('button',{name:'Borrar todas las fichas'}).click();
  assert.equal(examplesCleared,false);
  admin.once('dialog',dialog=>dialog.accept('BORRAR FICHAS'));
  await admin.getByRole('button',{name:'Borrar todas las fichas'}).click();
  await admin.getByText('Fichas vaciadas: 1. Perfiles ficticios borrados: 1.',{exact:true}).waitFor();
  for (const page of pages) assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  assert.deepEqual(exceptions,[]);
  console.log(`Edge: pedidos ${localPg ? 'con API y PostgreSQL local' : 'con fixture HTTP'}, cuentas, recuperación, postulación, revisión y paneles por rol.`);
} finally { await browser.close(); server.close(); }
