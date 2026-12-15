-- Datos ficticios. Ejecutar únicamente en una base aislada de vista previa o local.
begin;

with groups(section,names,services,practice) as (values
  ('limpieza',array['Alba Niebla','Mara Trébol','Lía Páramo','Inés Cumbre','Vera Lluvia'],
    array['departamento','cocina','mudanza','bano','alfombra'],'limpieza de espacios del hogar'),
  ('plomeria',array['Nico Duna','Bruno Aliso','Leo Bruma','Darío Ladera','Mateo Cauce'],
    array['fuga','griferia','desague','inodoro','tanque'],'atención de instalaciones de agua'),
  ('electricidad',array['Iris Sendero','Luz Cardón','Hugo Nevado','Eva Lucero','Noé Mirador'],
    array['tomacorriente','interruptor','corte','tablero','ducha'],'revisión de puntos eléctricos del hogar'),
  ('instalaciones',array['Rita Sierra','Teo Viento','Ada Arrayán','Saúl Laurel','Simón Risco'],
    array['televisor','repisa','luminaria','cortina','espejo'],'montajes pequeños a domicilio'),
  ('auto',array['Ciro Valle','Nora Escarcha','Elías Colina','Alma Roble','Omar Arcilla'],
    array['lavado','interior','bateria','carga','revision'],'cuidado básico de vehículos')
)
insert into market_private.catalog_example_workers(
  slug,name,bio,experience_years,public_references,example_score,service_ids
)
select section||'-'||i,names[i],
  'Personaje ficticio para mostrar una ficha de profesional con experiencia en '||practice||'.',
  (i+2)::smallint,
  'Referencia simulada: coordinación de una visita de '||practice||' dentro del horario acordado.',
  (4.3+i*0.1)::numeric,
  array['ejemplo-'||section||'-'||services[i],'ejemplo-'||section||'-'||services[1+i%5]]
from groups cross join generate_series(1,5) i
on conflict (slug) do nothing;

commit;
