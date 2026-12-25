-- Development seed. Fictional data only. Safe to run again: it restores these rows
-- to the values below and leaves sessions and orders alone.
--
-- The staff users must already exist in auth.users. Locally, scripts/dev-db.sh creates them.
-- Anywhere else the foreign key fails and the whole seed rolls back, on purpose.
--
-- IDs are valid v4 UUIDs. The first digit says the table:
--   1 merchants, 2 dining_tables, 3 menu_sections, 4 products, 5 option_groups,
--   6 options, 7 staff_members, 9 auth.users and accounts, a QR tokens

begin;

insert into orders.merchants (id, name) values
  ('10000000-0000-4000-8000-000000000001', 'Bar La Gaviota Inventada'),
  ('10000000-0000-4000-8000-000000000002', 'Cafetería Luna Ficticia')
on conflict (id) do update set name = excluded.name;

-- Their names, which staff_members copies. A rerun undoes any change of name.
insert into orders.accounts (user_id, display_name) values
  ('90000000-0000-4000-8000-000000000001', 'Camarera de prueba'),
  ('90000000-0000-4000-8000-000000000002', 'Encargada de prueba'),
  ('90000000-0000-4000-8000-000000000003', 'Camarero de prueba'),
  ('90000000-0000-4000-8000-000000000004', 'Tablet de prueba'),
  ('90000000-0000-4000-8000-000000000005', 'Camarero de otro local'),
  ('90000000-0000-4000-8000-000000000006', 'Tablet de otro local')
on conflict (user_id) do update set display_name = excluded.display_name;

-- Only one waiter is on shift, so the second merchant does not accept orders. A rerun goes
-- back to that on purpose: tests rely on it, and it lets the first merchant take orders again.
-- Tablets have no shift. The waiter off shift also manages the second merchant, to try choosing
-- between two.
insert into orders.staff_members (id, merchant_id, user_id, display_name, role, is_active, on_shift_since) values
  ('70000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
   '90000000-0000-4000-8000-000000000001', 'Camarera de prueba', 'waiter', true, now()),
  ('70000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001',
   '90000000-0000-4000-8000-000000000002', 'Encargada de prueba', 'manager', true, null),
  ('70000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001',
   '90000000-0000-4000-8000-000000000003', 'Camarero de prueba', 'waiter', true, null),
  ('70000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000001',
   '90000000-0000-4000-8000-000000000004', 'Tablet de prueba', 'station', true, null),
  ('70000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000002',
   '90000000-0000-4000-8000-000000000005', 'Camarero de otro local', 'waiter', true, null),
  ('70000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000002',
   '90000000-0000-4000-8000-000000000006', 'Tablet de otro local', 'station', true, null),
  ('70000000-0000-4000-8000-000000000007', '10000000-0000-4000-8000-000000000002',
   '90000000-0000-4000-8000-000000000003', 'Camarero de prueba', 'manager', true, null)
on conflict (id) do update set
  user_id = excluded.user_id, display_name = excluded.display_name, role = excluded.role,
  is_active = excluded.is_active, on_shift_since = excluded.on_shift_since;

-- Whatever table has one of these labels gives it up, or restoring the rows below would fail.
update orders.dining_tables set is_active = false
where is_active and (merchant_id, label) in (
    ('10000000-0000-4000-8000-000000000001', 'Terraza 1'),
    ('10000000-0000-4000-8000-000000000001', 'Terraza 2'),
    ('10000000-0000-4000-8000-000000000001', 'Terraza 3'),
    ('10000000-0000-4000-8000-000000000002', 'Mesa 1'));

insert into orders.dining_tables (id, merchant_id, label, qr_token) values
  ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'Terraza 1', 'a0000000-0000-4000-8000-000000000001'),
  ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001', 'Terraza 2', 'a0000000-0000-4000-8000-000000000002'),
  ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001', 'Terraza 3', 'a0000000-0000-4000-8000-000000000003'),
  ('20000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000002', 'Mesa 1',    'a0000000-0000-4000-8000-000000000004')
on conflict (id) do update set
  label = excluded.label, qr_token = excluded.qr_token, is_active = true;

insert into orders.menu_sections (id, merchant_id, name_es, name_en, position) values
  ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'Bebidas',          'Drinks',              1),
  ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000001', 'Raciones',         'Sharing plates',      2),
  ('30000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000001', 'Bocadillos y hamburguesas', 'Sandwiches and burgers', 3),
  ('30000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000001', 'Postres y cafés',  'Desserts and coffee', 4),
  ('30000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000002', 'Desayunos',        'Breakfast',           1)
on conflict (id) do update set
  name_es = excluded.name_es, name_en = excluded.name_en, position = excluded.position, is_active = true;

-- A product declares only its own allergens. Those that depend on a choice are on the option,
-- which can only add allergens: an option must never replace an ingredient of the product.
insert into orders.products
  (id, merchant_id, menu_section_id, category, station, name_es, name_en,
   description_es, description_en, price_cents, allergens, is_available, position)
select
  ('40000000-0000-4000-8000-0000000000' || p.n)::uuid,
  ('10000000-0000-4000-8000-00000000000' || p.merchant)::uuid,
  ('30000000-0000-4000-8000-00000000000' || p.section)::uuid,
  p.category, p.station, p.name_es, p.name_en, p.description_es, p.description_en,
  p.price_cents, p.allergens::text[], p.is_available, p.n::integer
from (values
  ('01', 1, 1, 'drink', 'bar',     'Caña de cerveza',        'Small draught beer',     null, null, 220, '{gluten}', true),
  ('02', 1, 1, 'drink', 'bar',     'Tinto de verano',        'Red wine spritzer',      null, null, 350, '{sulphites}', true),
  ('03', 1, 1, 'drink', 'bar',     'Refresco',               'Soft drink',             null, null, 280, '{}', true),
  ('04', 1, 1, 'drink', 'bar',     'Agua mineral 50 cl',     'Still water 50 cl',      null, null, 200, '{}', true),
  ('05', 1, 2, 'food',  'kitchen', 'Patatas bravas',         'Spicy fried potatoes',   'Con salsa a elegir', 'With a sauce of your choice', 650, '{}', true),
  ('06', 1, 2, 'food',  'kitchen', 'Croquetas de jamón',     'Ham croquettes',         '8 unidades', '8 pieces', 950, '{gluten,eggs,milk}', true),
  ('07', 1, 2, 'food',  'kitchen', 'Calamares a la andaluza', 'Fried squid',           null, null, 1250, '{gluten,molluscs}', true),
  ('08', 1, 2, 'food',  'kitchen', 'Gambas al ajillo',       'Garlic prawns',          null, null, 1390, '{crustaceans,sulphites}', false),
  ('09', 1, 2, 'food',  'kitchen', 'Pimientos de Padrón',    'Fried Padrón peppers',   'Unos pican y otros no', 'Some are hot, some are not', 700, '{}', true),
  ('10', 1, 3, 'food',  'kitchen', 'Bocadillo de tortilla',  'Spanish omelette sandwich', null, null, 550, '{gluten,eggs}', true),
  ('11', 1, 3, 'food',  'kitchen', 'Bocadillo de calamares', 'Fried squid sandwich',   null, null, 750, '{gluten,molluscs}', true),
  ('12', 1, 3, 'food',  'kitchen', 'Hamburguesa de ternera', 'Beef burger',            'Con lechuga, tomate y patatas', 'With lettuce, tomato and chips', 1150, '{gluten,sesame}', true),
  ('13', 1, 4, 'food',  'kitchen', 'Tarta de queso',         'Cheesecake',             null, null, 550, '{gluten,eggs,milk}', true),
  ('14', 1, 4, 'food',  'kitchen', 'Sorbete de limón',       'Lemon sorbet',           null, null, 450, '{}', true),
  ('15', 1, 4, 'drink', 'bar',     'Café',                   'Coffee',                 null, null, 150, '{}', true),
  ('16', 2, 5, 'food',  'kitchen', 'Tostada con tomate',     'Toast with tomato',      null, null, 300, '{gluten}', true)
) as p (n, merchant, section, category, station, name_es, name_en, description_es, description_en, price_cents, allergens, is_available)
on conflict (id) do update set
  menu_section_id = excluded.menu_section_id, category = excluded.category, station = excluded.station,
  name_es = excluded.name_es, name_en = excluded.name_en,
  description_es = excluded.description_es, description_en = excluded.description_en,
  price_cents = excluded.price_cents, allergens = excluded.allergens,
  is_available = excluded.is_available, is_active = true, position = excluded.position;

insert into orders.option_groups
  (id, merchant_id, product_id, name_es, name_en, min_choices, max_choices, position)
select
  ('50000000-0000-4000-8000-00000000000' || g.n)::uuid, '10000000-0000-4000-8000-000000000001',
  ('40000000-0000-4000-8000-0000000000' || g.product)::uuid,
  g.name_es, g.name_en, g.min_choices, g.max_choices, g.n
from (values
  (1, '02', 'Mezcla',             'Mixer',      1, 1),
  (2, '03', 'Sabor',              'Flavour',    1, 1),
  (3, '05', 'Salsa',              'Sauce',      1, 1),
  (4, '07', 'Extras',             'Extras',     0, 1),
  (5, '10', 'Extras',             'Extras',     0, 2),
  (6, '12', 'Punto de la carne',  'How cooked', 1, 1),
  (7, '12', 'Extras',             'Extras',     0, 3),
  (8, '15', 'Tipo',               'Type',       1, 1)
) as g (n, product, name_es, name_en, min_choices, max_choices)
on conflict (id) do update set
  product_id = excluded.product_id, name_es = excluded.name_es, name_en = excluded.name_en,
  min_choices = excluded.min_choices, max_choices = excluded.max_choices, position = excluded.position;

insert into orders.options
  (id, merchant_id, option_group_id, name_es, name_en, price_delta_cents, allergens, position)
select
  ('60000000-0000-4000-8000-0000000000' || o.n)::uuid, '10000000-0000-4000-8000-000000000001',
  ('50000000-0000-4000-8000-00000000000' || o.option_group)::uuid,
  o.name_es, o.name_en, o.price_delta_cents, o.allergens::text[], o.n::integer
from (values
  ('01', 1, 'Con limón',      'With lemon soda',  0, '{}'),
  ('02', 1, 'Con gaseosa',    'With plain soda',  0, '{}'),
  ('03', 2, 'Cola',           'Cola',             0, '{}'),
  ('04', 2, 'Naranja',        'Orange',           0, '{}'),
  ('05', 2, 'Limón',          'Lemon',            0, '{}'),
  ('06', 3, 'Brava',          'Spicy',            0, '{gluten}'),
  ('07', 3, 'Alioli',         'Garlic mayonnaise', 0, '{eggs}'),
  ('08', 3, 'Mixta',          'Both',             0, '{gluten,eggs}'),
  ('09', 4, 'Alioli',         'Garlic mayonnaise', 100, '{eggs}'),
  ('10', 5, 'Queso',          'Cheese',           100, '{milk}'),
  ('11', 5, 'Pimiento frito', 'Fried pepper',     80, '{}'),
  ('12', 6, 'Poco hecha',     'Rare',             0, '{}'),
  ('13', 6, 'Al punto',       'Medium',           0, '{}'),
  ('14', 6, 'Muy hecha',      'Well done',        0, '{}'),
  ('15', 7, 'Queso',          'Cheese',           100, '{milk}'),
  ('16', 7, 'Beicon',         'Bacon',            150, '{}'),
  ('17', 7, 'Huevo frito',    'Fried egg',        120, '{eggs}'),
  ('18', 8, 'Solo',           'Espresso',         0, '{}'),
  ('19', 8, 'Cortado',        'With a dash of milk', 0, '{milk}'),
  ('20', 8, 'Con leche',      'With milk',        0, '{milk}'),
  ('21', 8, 'Con bebida de soja', 'With soy drink', 20, '{soybeans}')
) as o (n, option_group, name_es, name_en, price_delta_cents, allergens)
on conflict (id) do update set
  option_group_id = excluded.option_group_id, name_es = excluded.name_es, name_en = excluded.name_en,
  price_delta_cents = excluded.price_delta_cents, allergens = excluded.allergens, is_available = true, position = excluded.position;

commit;
