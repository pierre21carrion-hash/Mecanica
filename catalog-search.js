(function (global) {
  'use strict';

  const groups = [
    ['limpieza', 'Limpieza del hogar', ['limpieza-1','limpieza-2','limpieza-3','limpieza-4']],
    ['plomeria', 'Plomería pequeña', ['plo_instalacion','plo_destape','plo_emergencia','plo-inspeccion']],
    ['electricidad', 'Electricidad pequeña', ['ele_punto','ele_luminaria','ele_emergencia','ele-tablero']],
    ['instalaciones', 'Instalaciones pequeñas', ['carpinteria-3','ele_luminaria']],
    ['auto', 'Auto en casa', ['det_basico','det_completo','auxilio-vial-1','mec_bateria','mec_general','mec_emergencia']],
  ];
  const groupInfo = {
    limpieza: {
      categories:['limpieza'],
      description:'Aseo, cuidado de superficies y limpieza de interiores en viviendas. Cada profesional indica su experiencia con distintos espacios y materiales.',
      capabilities:'Evaluación del espacio, priorización de zonas y cuidado de acabados y superficies.',
    },
    plomeria: {
      categories:['plomeria'],
      description:'Revisión y mantenimiento de instalaciones de agua de uso doméstico, con atención a problemas accesibles y de alcance pequeño.',
      capabilities:'Identificación de pérdidas, revisión de conexiones, detección de obstrucciones y comprobación del funcionamiento después de intervenir.',
    },
    electricidad: {
      categories:['electricidad'],
      description:'Revisión de puntos eléctricos domésticos y diagnóstico de fallas localizadas. El trabajo se define según el estado de la instalación y la acreditación necesaria.',
      capabilities:'Evaluación del estado de conexiones y dispositivos, diagnóstico de fallas y comprobación del funcionamiento.',
    },
    instalaciones: {
      categories:[],
      description:'Montajes pequeños en el hogar que requieren fijación, nivelación y cuidado de las superficies.',
      capabilities:'Revisión del soporte y del peso, selección del anclaje adecuado y comprobación del montaje.',
    },
    auto: {
      categories:['detailing','auxilio-vial'],
      description:'Cuidado y revisión básica del vehículo donde está estacionado, dentro del alcance que indica cada profesional.',
      capabilities:'Evaluación visual, cuidado de superficies del vehículo e identificación de problemas que requieren atención de taller.',
    },
  };
  const exampleSections = [
    ['limpieza', [
      ['departamento','Limpieza de departamento','Barrer, trapear y limpiar superficies de habitaciones, cocina y baño.','Limpieza de vidrios exteriores.','aseo limpiar departamento casa'],
      ['cocina','Limpieza profunda de cocina','Desengrasar superficies accesibles y limpiar el exterior de los electrodomésticos.','Desmontaje o reparación de electrodomésticos.','limpieza profunda'],
      ['mudanza','Limpieza después de mudanza','Quitar polvo y limpiar pisos y superficies de espacios desocupados.','Retiro de escombros.','fin de arriendo'],
      ['bano','Limpieza profunda de baño','Limpiar ducha, lavamanos, inodoro y azulejos accesibles.','Reparaciones de plomería.','aseo baño sarro'],
      ['alfombra','Lavado de alfombra','Aspirar y lavar una alfombra removible según su material.','Restauración o reparación de fibras.','lavado tapete'],
    ]],
    ['plomeria', [
      ['fuga','Revisión de fuga de agua','Revisar una fuga visible en una unión, grifo o desagüe accesible.','Rotura de paredes y detección en tuberías ocultas.','plomero goteo fuga'],
      ['griferia','Cambio de grifería','Retirar una llave dañada e instalar una compatible en el mismo punto.','Modificar la tubería o comprar la grifería.','llave dañada grifo plomero'],
      ['desague','Destape de desagüe','Revisar y destapar un desagüe accesible en lavamanos o cocina.','Destape de colectores o tuberías principales.','desagüe tapado sifón plomero'],
      ['inodoro','Destape de inodoro','Atender una obstrucción localizada y comprobar la descarga.','Destape de la red sanitaria del edificio.','se tapa el inodoro baño tapado plomero'],
      ['tanque','Ajuste del tanque del inodoro','Revisar el mecanismo de llenado y descarga y ajustar piezas accesibles.','Cambio del inodoro o reparación del piso.','flotador descarga plomero'],
    ]],
    ['electricidad', [
      ['tomacorriente','Revisión de tomacorriente','Inspeccionar un punto eléctrico y comprobar su conexión.','Instalación de un circuito nuevo.','enchufe toma corriente electricista'],
      ['interruptor','Cambio de interruptor','Revisar y reemplazar un interruptor compatible en el mismo punto.','Canalización o instalación de cableado nuevo.','apagador electricista'],
      ['corte','Diagnóstico de corte parcial','Revisar una pérdida de energía en una zona de la vivienda.','Intervención en el medidor o en la red pública.','cortocircuito no hay luz electricista'],
      ['tablero','Inspección de tablero eléctrico','Evaluar el tablero y documentar el hallazgo para definir el alcance.','Cambio de tablero o aumento de carga.','disyuntor breaker electricista'],
      ['ducha','Diagnóstico de ducha eléctrica','Revisar el equipo y el punto de conexión para determinar el alcance.','Instalación de circuitos nuevos.','ducha eléctrica electricista'],
    ]],
    ['instalaciones', [
      ['televisor','Instalación de soporte para televisor','Montar un soporte compatible en una pared apta y nivelar el televisor.','Compra del soporte o cableado empotrado.','montar tv instalar televisor'],
      ['repisa','Instalación de repisa','Fijar y nivelar una repisa en una pared apta para su carga.','Fabricación de la repisa o intervención estructural.','estante repisas'],
      ['luminaria','Montaje de luminaria','Montar una luminaria compatible en un punto eléctrico existente.','Instalación de un circuito nuevo.','lámpara instalar foco'],
      ['cortina','Instalación de cortina','Fijar barras o soportes y comprobar que la cortina corra bien.','Fabricación o compra de cortinas.','cortina cortinas riel'],
      ['espejo','Instalación de espejo','Fijar un espejo con un sistema adecuado al peso y tipo de pared.','Corte de vidrio o reparación de la pared.','colgar espejo'],
    ]],
    ['auto', [
      ['lavado','Lavado exterior de auto','Lavar la carrocería, los vidrios exteriores y las ruedas.','Pulido o corrección de pintura.','lavar carro lavado de auto detailing'],
      ['interior','Aspirado y limpieza interior','Aspirar y limpiar superficies interiores accesibles.','Desmontaje de asientos o restauración de tapicería.','lavar carro detailing'],
      ['bateria','Arranque auxiliar de batería','Revisar el estado inicial y asistir el arranque si se puede hacer de forma segura.','Venta de batería o reparación en sitio.','batería descargada no arranca'],
      ['carga','Revisión de batería y carga','Realizar una comprobación básica de batería y sistema de carga.','Reemplazo de alternador o cableado.','batería no arranca'],
      ['revision','Revisión básica del vehículo','Inspección visual de luces, neumáticos y niveles accesibles.','Diagnóstico de taller o reparación mecánica.','auto carro revisión visual'],
    ]],
  ];
  const exampleServices=exampleSections.flatMap(([category_id,entries])=>entries.map(([key,name,included_work,excluded_work,keywords])=>({
    id:`ejemplo-${category_id}-${key}`,category_id,name,included_work,excluded_work,keywords,example:true
  })));
  const exampleGroups=groups.map(([id,name])=>[id,name,exampleServices.filter(s=>s.category_id===id).map(s=>s.id)]);
  const topics = [
    ['plomería|plomero|plomeria pequeña', groups[1][2]],
    ['fuga|fuga de agua|gotea|escape de agua', ['plo_emergencia','plo-inspeccion']],
    ['se tapa el inodoro|baño tapado|inodoro tapado|desagüe tapado|cañería tapada|destape', ['plo_destape']],
    ['llave dañada|llave de agua|grifo|grifería', ['plo_instalacion']],
    ['electricidad|electricista|electricidad pequeña', groups[2][2]],
    ['cortocircuito|corto circuito|hace corto|no hay luz|sin luz|se fue la luz', ['ele_emergencia','ele-tablero']],
    ['ducha eléctrica|ducha sin luz', [], ['ele_punto','ele-tablero']],
    ['tomacorriente|enchufe|toma corriente', ['ele_punto']],
    ['limpieza|limpieza del hogar', groups[0][2]],
    ['limpiar departamento|aseo de departamento|limpieza de casa', ['limpieza-1']],
    ['limpieza profunda|limpiar cocina', ['limpieza-2']],
    ['lavar carro|lavado de auto|lavado carro|lavar coche|detailing', ['det_basico','det_completo']],
    ['batería|batería descargada|no arranca|no prende el carro', ['auxilio-vial-1','mec_bateria','mec_emergencia']],
    ['instalar televisor|montar tv|soporte de televisión|cortina|instalar cortinas', [], ['carpinteria-3']],
    ['repisa|repisas|estante|instalar repisa', ['carpinteria-3']],
    ['luminaria|lámpara|instalar foco', ['ele_luminaria']],
  ];

  function normalize(value) {
    return String(value ?? '').toLowerCase().normalize('NFD').replace(/\p{M}/gu, '')
      .replace(/[^a-z0-9]+/g, ' ').trim();
  }

  function oneEdit(a, b) {
    if (a.length < 5 || Math.abs(a.length - b.length) > 1) return false;
    let i = 0;
    while (i < a.length && a[i] === b[i]) i++;
    if (a.length === b.length) return a.slice(i + 1) === b.slice(i + 1) ||
      (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2));
    return a.length > b.length ? a.slice(i + 1) === b.slice(i) : a.slice(i) === b.slice(i + 1);
  }

  const intents = topics.flatMap(([labels, ids, related = []]) =>
    labels.split('|').map(label => ({ label, key: normalize(label), ids, related })));
  const pilotIds = new Set(groups.flatMap(([, , ids]) => ids));

  function search(query, services, categories) {
    const term = normalize(query);
    if (!term) return { matches: [], related: [] };
    const rows = services.filter(service => pilotIds.has(service.id) || service.example);
    const byId = ids => ids.flatMap(id => rows.filter(row => row.id === id));
    const topic = intents.find(intent => intent.key === term) ??
      intents.find(intent => oneEdit(term, intent.key));
    if (topic && !rows.some(service=>service.example)) return { matches: byId(topic.ids), related: byId(topic.related) };
    const words = term.split(' ').filter(word => word.length > 2);
    const scored = rows.map(service => {
      const category = categories.find(item => item.id === service.category_id);
      const aliases = intents.filter(intent => intent.ids.includes(service.id)).map(intent => intent.key);
      const hay = normalize([service.name, service.description, category?.name,
        category?.description, service.keywords, service.problems, ...aliases].join(' '));
      const tokens = hay.split(' ');
      const score = words.filter(word => tokens.some(token => token === word || oneEdit(word, token))).length;
      return { service, score, exact: hay.includes(term) || (words.length > 0 && score === words.length) };
    }).sort((a, b) => b.score - a.score);
    return {
      matches: scored.filter(row => row.exact).map(row => row.service),
      related: scored.filter(row => row.score > 0 && !row.exact).slice(0, 4).map(row => row.service),
    };
  }

  function suggestions(query, services, categories) {
    const term = normalize(query);
    if (term.length < 2) return [];
    const names = search(query, services, categories).matches.map(service => service.name);
    return [...new Set([...names, ...intents.filter(intent => intent.key.includes(term))
      .map(intent => intent.label)])].slice(0, 5);
  }

  const catalog = { groups, groupInfo, pilotIds, search, suggestions, exampleServices, exampleGroups };
  if (typeof module !== 'undefined') module.exports = catalog;
  else global.A_PUNTO_SEARCH = catalog;
})(globalThis);
