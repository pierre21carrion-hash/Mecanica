import assert from 'node:assert/strict';
import { test } from 'node:test';
import catalog from '../catalog-search.js';
import { readSettings } from '../server/settings.mjs';

const category = { id: 'plomeria', name: 'Plomería pequeña' };

test('incluye 25 servicios ficticios separados del piloto y los deshabilita en producción', () => {
  const { exampleGroups, exampleServices, pilotIds } = catalog;
  assert.deepEqual(exampleGroups.map(group=>group[2].length),[5,5,5,5,5]);
  assert.equal(new Set(exampleServices.map(s=>s.id)).size,25);
  assert.ok(exampleServices.every(s=>s.example && !pilotIds.has(s.id) && !Object.hasOwn(s,'base_price')));
  const examples=exampleGroups.map(([id,name])=>({id,name}));
  for (const query of ['limpieza profunda','fuga','cortocircuito','instalar televisor','no arranca']) {
    assert.ok(catalog.search(query,exampleServices,examples).matches.length,query);
  }
  const settings={A_PUNTO_CATALOG_EXAMPLES:'1',VERCEL:'1'};
  assert.equal(readSettings({...settings,VERCEL_ENV:'preview'}).CATALOG_EXAMPLES,true);
  assert.equal(readSettings({...settings,VERCEL_ENV:'production'}).CATALOG_EXAMPLES,false);
  assert.equal(readSettings(settings).CATALOG_EXAMPLES,false);
});
const rows = [
  ['plo_emergencia','Fuga activa de agua'], ['plo_destape','Destape de desagüe'],
  ['plo_instalacion','Instalación de grifería'], ['ele_emergencia','Pérdida parcial de energía'],
  ['ele_punto','Revisión de un punto eléctrico'], ['ele_luminaria','Instalación de luminaria'],
  ['limpieza-1','Limpieza regular de departamento'], ['limpieza-2','Limpieza profunda de cocina'],
  ['det_basico','Lavado básico exterior'], ['auxilio-vial-1','Arranque auxiliar de batería'],
  ['carpinteria-3','Instalación de repisas'],
].map(([id, name]) => ({ id, name, category_id: id.startsWith('plo') ? category.id : '' }));

test('resuelve sinónimos ecuatorianos, tildes y errores comunes', () => {
  const queries = {
    'plomería':'plo_emergencia', plomero:'plo_emergencia', fuga:'plo_emergencia',
    'se tapa el inodoro':'plo_destape', 'desagüe tapado':'plo_destape', 'llave dañada':'plo_instalacion',
    electricidad:'ele_punto', electricista:'ele_punto', cortocircuito:'ele_emergencia',
    'no hay luz':'ele_emergencia', tomacorriente:'ele_punto', limpieza:'limpieza-1',
    'limpiar departamento':'limpieza-1', 'limpieza profunda':'limpieza-2',
    'lavar carro':'det_basico', 'lavado de auto':'det_basico', detailing:'det_basico',
    batería:'auxilio-vial-1', 'no arranca':'auxilio-vial-1', repisa:'carpinteria-3',
    luminaria:'ele_luminaria', 'plomria':'plo_emergencia', 'batreía':'auxilio-vial-1',
  };
  for (const [query, id] of Object.entries(queries)) {
    for (const input of [query, query.normalize('NFD').replace(/\p{M}/gu, '')]) {
      assert.ok(catalog.search(input, rows, [category]).matches.some(row => row.id === id), input);
    }
  }
});

test('distingue alternativas de servicios inexistentes y no fabrica coincidencias', () => {
  for (const [query, id] of [['instalar televisor','carpinteria-3'],['cortina','carpinteria-3'],['ducha eléctrica','ele_punto']]) {
    const result = catalog.search(query, rows, [category]);
    assert.deepEqual(result.matches, []);
    assert.equal(result.related[0]?.id, id);
  }
  assert.deepEqual(catalog.search('afinar piano', rows, []), { matches: [], related: [] });
  assert.deepEqual(catalog.search('fuga', [], []), { matches: [], related: [] });
  assert.ok(catalog.suggestions('plom', [], []).includes('plomero'));
});

test('indexa descripción, categoría y palabras clave sin mostrar servicios fuera del piloto', () => {
  const service = { ...rows[0], description: 'Escape en la tubería', keywords: ['goterón'], problems: ['agua debajo del fregadero'] };
  for (const input of ['escape en la tuberia', 'goteron', 'agua debajo del fregadero']) {
    assert.equal(catalog.search(input, [service], [category]).matches[0]?.id, service.id);
  }
  assert.equal(catalog.search('arquitectura', [{ id: 'arquitectura-1', name: 'Arquitectura' }], []).matches.length, 0);
});
