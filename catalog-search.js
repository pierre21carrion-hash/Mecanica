(function (global) {
  'use strict';

  const groups = [
    ['limpieza', 'Limpieza del hogar', ['limpieza-1','limpieza-2','limpieza-3','limpieza-4']],
    ['plomeria', 'Plomería pequeña', ['plo_instalacion','plo_destape','plo_emergencia','plo-inspeccion']],
    ['electricidad', 'Electricidad pequeña', ['ele_punto','ele_luminaria','ele_emergencia','ele-tablero']],
    ['instalaciones', 'Instalaciones pequeñas', ['carpinteria-3','ele_luminaria']],
    ['auto', 'Auto en casa', ['det_basico','det_completo','auxilio-vial-1','mec_bateria','mec_general','mec_emergencia']],
  ];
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
    const rows = services.filter(service => pilotIds.has(service.id));
    const byId = ids => ids.flatMap(id => rows.filter(row => row.id === id));
    const topic = intents.find(intent => intent.key === term) ??
      intents.find(intent => oneEdit(term, intent.key));
    if (topic) return { matches: byId(topic.ids), related: byId(topic.related) };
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

  const catalog = { groups, pilotIds, search, suggestions };
  if (typeof module !== 'undefined') module.exports = catalog;
  else global.A_PUNTO_SEARCH = catalog;
})(globalThis);
