begin;

alter table public.categories add column sector_group text not null default 'Hogar y mantenimiento';
alter table public.services
  add column price_ceiling numeric(10,2) check (price_ceiling between 0 and 100000),
  add column request_modes text[] check (cardinality(request_modes) > 0 and request_modes <@
    array['agendado','emergencia','cotizacion','visita_tecnica','proyecto']::text[]),
  add column requires_credential boolean not null default false;

grant insert(sector_group), update(sector_group) on public.categories to authenticated;
grant insert(price_ceiling,request_modes,requires_credential), update(price_ceiling,request_modes,requires_credential)
  on public.services to authenticated;

update public.categories set sector_group = 'Vehículos' where id in ('mecanica','detailing');
update public.categories set sector_group = 'Construcción y obra' where id = 'contratistas';

create temporary table catalog_seed (
  id text, name text, sector_group text, question text, credential boolean, jobs jsonb
) on commit drop;

insert into catalog_seed values
('electromecanica','Electromecánica automotriz','Vehículos','Marca, modelo, año y testigos encendidos',false,
 '[ ["Diagnóstico de sistema eléctrico",25,55,60], ["Revisión del alternador",30,80,90], ["Detección de consumo parasitario",40,95,120], ["Reparación de motor de arranque",60,180,120] ]'),
('latoneria','Latonería y pintura','Vehículos','Modelo, pieza afectada y tamaño del daño',false,
 '[ ["Evaluación de abolladura",18,35,45], ["Desabollado de panel pequeño",45,100,90], ["Retoque de rayón",35,90,90], ["Cotización de pintura de panel",95,260,60,"cotizacion"] ]'),
('llantas','Llantas y alineación','Vehículos','Medida de la llanta y tipo de vehículo',false,
 '[ ["Cambio de rueda con repuesto",18,35,45], ["Reparación de pinchazo",15,35,45], ["Balanceo de ruedas",22,50,60], ["Evaluación de desgaste y alineación",25,55,60,"visita_tecnica"] ]'),
('auxilio-vial','Auxilio vial','Vehículos','Vehículo, ubicación y asistencia requerida',false,
 '[ ["Arranque auxiliar de batería",25,45,45,"emergencia"], ["Cambio urgente de rueda",25,50,45,"emergencia"], ["Entrega de combustible",25,50,45,"emergencia"], ["Traslado con grúa dentro de Quito",55,140,90,"emergencia"] ]'),
('cerrajeria','Cerrajería','Hogar y mantenimiento','Tipo de cerradura y acceso al inmueble',false,
 '[ ["Apertura urgente de puerta",28,80,45,"emergencia"], ["Cambio de cilindro",30,75,60], ["Instalación de cerradura adicional",38,120,90], ["Ajuste de puerta y pestillo",25,65,60] ]'),
('carpinteria','Carpintería','Hogar y mantenimiento','Tipo de madera, medidas y estado actual',false,
 '[ ["Reparación de bisagras",25,60,60], ["Armado de mueble",30,95,90], ["Instalación de repisas",30,90,90], ["Mueble a medida",200,1200,90,"proyecto"] ]'),
('pintura','Pintura','Hogar y mantenimiento','Superficie aproximada, altura y estado de las paredes',false,
 '[ ["Retoque de pared interior",30,85,90], ["Pintura de habitación",90,240,180,"cotizacion"], ["Pintura de puertas",45,120,120], ["Pintura exterior de fachada",220,1000,90,"proyecto"] ]'),
('vidrieria','Vidriería y aluminio','Hogar y mantenimiento','Medidas, espesor y tipo de estructura',false,
 '[ ["Medición para reemplazo de vidrio",20,45,45,"visita_tecnica"], ["Ajuste de ventana corrediza",30,85,60], ["Instalación de espejo",35,95,90], ["Ventana de aluminio a medida",130,500,60,"cotizacion"] ]'),
('tapiceria','Tapicería','Hogar y mantenimiento','Mueble, medidas y tela de preferencia',false,
 '[ ["Reparación de costuras",25,70,60], ["Cambio de espuma de asiento",35,95,90], ["Retapizado de silla",45,115,120,"cotizacion"], ["Retapizado de sofá",140,450,90,"proyecto"] ]'),
('limpieza','Limpieza del hogar','Hogar y mantenimiento','Tamaño del inmueble y áreas prioritarias',false,
 '[ ["Limpieza regular de departamento",25,60,120], ["Limpieza profunda de cocina",35,90,120], ["Limpieza posterior a mudanza",55,150,180,"cotizacion"], ["Lavado de alfombra",30,80,90] ]'),
('jardineria','Jardinería','Hogar y mantenimiento','Área del jardín y acceso a agua',false,
 '[ ["Corte de césped",25,60,60], ["Poda de setos",30,95,90], ["Limpieza de jardín",35,90,120], ["Diseño de jardín pequeño",90,350,90,"proyecto"] ]'),
('fumigacion','Fumigación','Hogar y mantenimiento','Plaga, área afectada y presencia de mascotas',false,
 '[ ["Inspección de plagas",25,50,60,"visita_tecnica"], ["Control de cucarachas",40,100,90], ["Control de roedores",60,150,120,"cotizacion"], ["Tratamiento de hormigas",35,85,90] ]'),
('mudanzas','Mudanzas y fletes','Hogar y mantenimiento','Origen, destino, pisos y volumen aproximado',false,
 '[ ["Flete de mueble individual",25,65,60], ["Mudanza de dormitorio",60,170,120,"cotizacion"], ["Embalaje de objetos frágiles",35,100,90], ["Mudanza de departamento",120,450,120,"cotizacion"] ]'),
('albanileria','Albañilería','Construcción y obra','Medidas, material del muro y alcance de la obra',false,
 '[ ["Resane de pared",30,90,90], ["Reparación de peldaño",45,120,120], ["Levantamiento de tabique",130,500,90,"cotizacion"], ["Ampliación de área pequeña",350,2500,120,"proyecto"] ]'),
('gypsum','Drywall y gypsum','Construcción y obra','Metros cuadrados, altura y acabado esperado',false,
 '[ ["Parche de drywall",35,85,90], ["Reparación de cielo raso",50,155,120], ["División interior de gypsum",120,550,90,"cotizacion"], ["Cielo raso con iluminación indirecta",250,1200,90,"proyecto"] ]'),
('pisos','Pisos y cerámica','Construcción y obra','Área, tipo de base y recubrimiento',false,
 '[ ["Cambio de baldosa suelta",28,75,60], ["Reparación de boquilla",35,95,90], ["Instalación de piso laminado",100,420,90,"cotizacion"], ["Colocación de cerámica en baño",140,520,90,"proyecto"] ]'),
('impermeabilizacion','Impermeabilización y techos','Construcción y obra','Origen aparente de la filtración y acceso a cubierta',false,
 '[ ["Inspección de filtración",25,65,60,"visita_tecnica"], ["Sellado de junta de cubierta",45,130,90], ["Mantenimiento de canaleta",38,110,90], ["Impermeabilización de terraza",150,780,90,"proyecto"] ]'),
('soldadura','Soldadura y metalmecánica','Construcción y obra','Material, grosor y medidas de la pieza',false,
 '[ ["Reparación de bisagra metálica",30,85,60], ["Soldadura de reja",45,135,90], ["Fabricación de pasamanos",110,420,90,"cotizacion"], ["Portón metálico a medida",270,1300,90,"proyecto"] ]'),
('topografia','Topografía','Construcción y obra','Extensión del terreno y propósito del levantamiento',true,
 '[ ["Reconocimiento de terreno",55,120,90,"visita_tecnica"], ["Levantamiento planimétrico",130,400,120,"cotizacion"], ["Replanteo de ejes",90,320,120,"cotizacion"], ["Modelo de curvas de nivel",200,750,120,"proyecto"] ]'),
('refrigeracion','Refrigeración y aire acondicionado','Técnicos especializados','Marca, capacidad y síntoma del equipo',false,
 '[ ["Mantenimiento de aire acondicionado",40,95,90], ["Diagnóstico de fuga",35,75,60,"visita_tecnica"], ["Instalación de unidad split",100,280,120,"cotizacion"], ["Diagnóstico de cámara refrigerada",65,170,90,"visita_tecnica"] ]'),
('electrodomesticos','Electrodomésticos','Técnicos especializados','Equipo, marca, modelo y descripción de la falla',false,
 '[ ["Diagnóstico de lavadora",25,45,60,"visita_tecnica"], ["Revisión de refrigeradora",28,55,60,"visita_tecnica"], ["Mantenimiento de secadora",35,80,90], ["Diagnóstico de horno eléctrico",30,65,60] ]'),
('gas','Instalación de gas','Técnicos especializados','Tipo de equipo e instalación existente',true,
 '[ ["Inspección de instalación de gas",38,85,60,"visita_tecnica"], ["Revisión de conexiones de cocina",35,80,60], ["Cambio de regulador",40,110,60], ["Instalación de línea certificada",150,500,90,"proyecto"] ]'),
('solar','Paneles solares','Técnicos especializados','Consumo mensual y características de la cubierta',true,
 '[ ["Evaluación de potencial solar",45,120,90,"visita_tecnica"], ["Limpieza de paneles solares",45,160,120], ["Diagnóstico de inversor",60,180,90,"visita_tecnica"], ["Diseño de sistema residencial",300,1600,120,"proyecto"] ]'),
('domotica','Domótica','Técnicos especializados','Sistema existente y equipos que se quieren automatizar',false,
 '[ ["Configuración de iluminación inteligente",30,90,90], ["Instalación de sensores",40,120,90], ["Configuración de control por voz",25,65,60], ["Automatización de vivienda",200,1000,120,"proyecto"] ]'),
('seguridad-electronica','Cámaras CCTV y alarmas','Técnicos especializados','Número de puntos previstos y tipo de inmueble',false,
 '[ ["Instalación de cámara IP",35,110,90], ["Diagnóstico de grabador",35,95,60], ["Configuración de alarma residencial",55,180,120], ["Diseño de sistema CCTV",120,800,90,"proyecto"] ]'),
('computadoras','Soporte de computadoras','Tecnología','Sistema operativo, marca y síntomas',false,
 '[ ["Diagnóstico de equipo lento",25,55,60], ["Instalación de sistema operativo",35,80,90], ["Respaldo de archivos",30,90,90], ["Actualización de memoria o disco",30,100,60] ]'),
('redes','Redes y WiFi','Tecnología','Proveedor de internet, área y número de equipos',false,
 '[ ["Diagnóstico de señal WiFi",25,55,60], ["Configuración de router",30,65,60], ["Instalación de nodo mesh",40,110,90], ["Tendido de red para oficina",100,500,90,"proyecto"] ]'),
('celulares','Reparación de celulares','Tecnología','Marca, modelo y daño visible',false,
 '[ ["Diagnóstico de celular",15,35,45], ["Cambio de batería",25,95,60,"cotizacion"], ["Cambio de pantalla",42,240,90,"cotizacion"], ["Revisión de puerto de carga",20,70,60] ]'),
('arquitectura','Arquitectura','Profesionales y consultoría','Ubicación, superficie y objetivo del proyecto',true,
 '[ ["Consulta arquitectónica",40,110,60], ["Levantamiento arquitectónico",85,300,120,"visita_tecnica"], ["Anteproyecto residencial",230,1600,120,"proyecto"], ["Planos de remodelación",180,980,120,"proyecto"] ]'),
('ingenieria-civil','Ingeniería civil','Profesionales y consultoría','Uso de la edificación, edad y alcance de revisión',true,
 '[ ["Inspección de fisuras",65,150,90,"visita_tecnica"], ["Evaluación estructural preliminar",120,420,120,"cotizacion"], ["Diseño de refuerzo",280,1600,120,"proyecto"], ["Memoria de cálculo",200,1200,120,"proyecto"] ]'),
('ingenieria-electrica','Ingeniería eléctrica','Profesionales y consultoría','Potencia estimada, uso del inmueble y documentación disponible',true,
 '[ ["Evaluación de tablero",55,140,90,"visita_tecnica"], ["Estudio de cargas",95,340,120,"cotizacion"], ["Diseño eléctrico residencial",160,850,120,"proyecto"], ["Inspección de puesta a tierra",60,170,90,"visita_tecnica"] ]'),
('interiores','Diseño de interiores','Profesionales y consultoría','Área, estilo deseado y presupuesto de referencia',false,
 '[ ["Asesoría de distribución",45,100,60], ["Selección de materiales",70,220,90,"cotizacion"], ["Diseño de habitación",130,540,90,"proyecto"], ["Visualización 3D de ambiente",90,370,90,"proyecto"] ]'),
('fiscalizacion','Fiscalización de obra','Profesionales y consultoría','Tipo, etapa y cronograma de obra',true,
 '[ ["Visita de control de avance",65,170,90,"visita_tecnica"], ["Revisión de planillas",70,220,90], ["Informe de conformidad",120,480,120,"cotizacion"], ["Fiscalización mensual",350,1800,120,"proyecto"] ]'),
('avaluos','Avalúos','Profesionales y consultoría','Tipo de bien, ubicación y finalidad del avalúo',true,
 '[ ["Inspección para avalúo residencial",65,140,90,"visita_tecnica"], ["Avalúo de departamento",100,260,90,"cotizacion"], ["Avalúo de lote",120,370,120,"cotizacion"], ["Informe de valoración comercial",200,750,120,"proyecto"] ]'),
('asesoria-legal','Asesoría legal básica','Profesionales y consultoría','Tema de consulta y documentación disponible',true,
 '[ ["Consulta de arrendamiento",35,90,60], ["Revisión de contrato simple",45,120,90], ["Consulta de propiedad horizontal",45,105,60], ["Orientación sobre trámites",35,85,60] ]'),
('contabilidad','Contabilidad','Profesionales y consultoría','Tipo de actividad y periodo contable',true,
 '[ ["Consulta tributaria inicial",30,75,60], ["Organización de registros",45,140,90], ["Revisión de obligaciones",50,160,90], ["Plan contable mensual",90,350,120,"cotizacion"] ]');

insert into public.categories(id,name,description,sector_group,questions)
select id, name, 'Servicios de ' || lower(name) || ' en Quito y sus valles.', sector_group,
  jsonb_build_array(jsonb_build_object('key','alcance','label',question,'type','text','required',true))
from catalog_seed on conflict (id) do nothing;

insert into public.services(id,category_id,name,description,mode,unit,base_price,price_ceiling,duration_minutes,requires_credential,request_modes)
select s.id || '-' || j.position, s.id, item->>0,
  (item->>0) || '. El profesional confirma el alcance, los materiales y el precio final.',
  case when item->>4='emergencia' then 'emergencia' else 'agendado' end,
  case when item->>4='emergencia' then 'emergencia_base' else 'fijo' end,
  (item->>1)::numeric, (item->>2)::numeric, (item->>3)::integer, s.credential,
  array[coalesce(item->>4,'agendado')]
from catalog_seed s cross join lateral jsonb_array_elements(s.jobs) with ordinality as j(item, position)
on conflict (id) do nothing;

insert into public.services(id,category_id,name,description,base_price,price_ceiling,duration_minutes,request_modes) values
 ('plo-inspeccion','plomeria','Inspección de instalaciones de agua','Ubicación de fugas y revisión de presión.',25,60,60,array['visita_tecnica']),
 ('ele-tablero','electricidad','Revisión de tablero eléctrico','Inspección de protecciones y circuitos.',35,90,90,array['visita_tecnica']),
 ('con-obra','contratistas','Remodelación interior','Levantamiento de alcance y planificación por hitos.',250,3000,120,array['proyecto'])
on conflict (id) do nothing;

update public.services set price_ceiling = greatest(base_price + extra_fee, round((base_price + extra_fee)*1.6,2))
where price_ceiling is null;

notify pgrst, 'reload schema';
commit;
