'use strict';

const demoApp=$('#demo-app');
const demoAccounts={cliente:'Cliente',profesional:'Profesional',alterno:'Segundo profesional',staff:'Staff',admin:'Administrador'};

async function showDemo() {
  if (!CONFIG.DEMO || !await ready) {
    demoApp.innerHTML='<h1>Demostración</h1><p>La demostración está disponible en el entorno local configurado.</p><a class="btn secondary" href="./">Volver al catálogo</a>';
    return;
  }
  let person;
  try { person=await profile(); } catch { person=null; }
  demoApp.innerHTML=`<h1>Demostración de A Punto</h1><p>Cambia de cuenta para recorrer el mismo pedido como cliente, profesional u operaciones.</p>
    <div class="actions">${Object.entries(demoAccounts).map(([key,label])=>`<button class="btn secondary" type="button" data-role="${key}">${label}</button>`).join('')}</div>
    <p id="demo-status" role="status">${person ? `Sesión de ${esc(person.full_name)}` : 'Selecciona una cuenta de prueba.'}</p>
    <div class="actions"><a class="btn primary" href="./">Catálogo</a><a class="btn secondary" href="workspace.html">Mi espacio</a>
    ${['staff','admin'].includes(person?.role) ? '<a class="btn secondary" href="admin.html">Operaciones</a>' : ''}</div>
    ${person?.role==='admin' ? '<section class="market-section" id="demo-controls"><h2>Simulador de pedidos</h2><p role="status">Cargando…</p></section>' : ''}`;
  if (person?.role!=='admin') return;
  const panel=$('#demo-controls');
  try {
    const page=await rpc('market_queue',{p_filters:{query:'DEMO-'},p_page:0});
    panel.innerHTML=`<h2>Simulador de pedidos</h2><form class="panel" data-simulate>
      ${marketField('Pedido',marketSelect('order',page.items.map(o=>[o.id,`${o.ref} · ${marketLabel(o.flow_status)}`])))}
      <div class="actions"><button class="btn primary" type="submit" name="action" value="avanzar">Avanzar estado</button>
      <button class="btn secondary" type="submit" name="action" value="mover">Mover en el mapa</button>
      <button class="btn secondary" type="submit" name="action" value="mensaje">Simular mensaje</button></div></form>`;
  } catch (error) { panel.textContent=error.message; }
}

demoApp.addEventListener('click',async event=>{
  const key=event.target.closest('[data-role]')?.dataset.role;
  if (!CONFIG.DEMO || !Object.hasOwn(demoAccounts,key)) return;
  const message=$('#demo-status');
  const buttons=[...demoApp.querySelectorAll('[data-role]')];
  buttons.forEach(button=>{button.disabled=true;});
  try {
    const { error }=await sb.auth.signInWithPassword({email:`${key}@a-punto.test`,password:'A-Punto-demo-26!'});
    if (error) throw new Error('No se pudo abrir la cuenta. Ejecuta npm run demo:seed en el entorno local.');
    await showDemo();
  } catch (error) { message.textContent=error.message; }
  finally { buttons.forEach(button=>{button.disabled=false;}); }
});

demoApp.addEventListener('submit',async event=>{
  if (!Object.hasOwn(event.target.dataset,'simulate')) return;
  event.preventDefault();
  const button=event.submitter, order=new FormData(event.target).get('order');
  if (!order) return;
  button.disabled=true;
  try {
    await rpc('market_simulate',{p_order:order,p_action:button.value,p_request_id:crypto.randomUUID()});
    await showDemo();
    $('#demo-status').textContent='Simulación registrada.';
  } catch (error) { $('#demo-status').textContent=error.message; }
  finally { button.disabled=false; }
});

showDemo();
