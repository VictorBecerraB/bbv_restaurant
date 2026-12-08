'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const { openDb } = require('../src/db');
const { createApp } = require('../src/app');

let server, base;
const tokens = {};

before(async () => {
  const app = createApp(openDb(), { jwtSecret: 'test' });
  await new Promise((ok) => { server = app.listen(0, ok); });
  base = `http://127.0.0.1:${server.address().port}/api/v1`;
  for (const [u, pin] of [['luis', '1234'], ['carlos', '1111'], ['ana', '4321'], ['admin', '0000'], ['carla', '2222']]) {
    tokens[u] = (await call('POST', '/auth/login', { username: u, pin })).body.token;
  }
});
after(() => server.close());

async function call(method, path, body, who) {
  const res = await fetch(base + path, {
    method,
    headers: { 'Content-Type': 'application/json', ...(who ? { Authorization: `Bearer ${tokens[who]}` } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return { status: res.status, body: await res.json() };
}

test('login correcto e incorrecto', async () => {
  const ok = await call('POST', '/auth/login', { username: 'luis', pin: '1234' });
  assert.equal(ok.status, 200);
  assert.equal(ok.body.user.role, 'waiter');
  assert.ok(ok.body.refreshToken);
  const mal = await call('POST', '/auth/login', { username: 'luis', pin: '9999' });
  assert.equal(mal.status, 401);
  assert.equal(mal.body.error.code, 'invalid_credentials');
  assert.equal((await call('POST', '/auth/login', { username: 'luis', pin: 'ab' })).status, 400);
});

test('refresh entrega un token nuevo y no acepta un access token', async () => {
  const l = await call('POST', '/auth/login', { username: 'ana', pin: '4321' });
  assert.equal((await call('POST', '/auth/refresh', { refreshToken: l.body.refreshToken })).status, 200);
  assert.equal((await call('POST', '/auth/refresh', { refreshToken: l.body.token })).status, 401);
});

test('sin token es 401 y con rol equivocado es 403', async () => {
  assert.equal((await call('GET', '/tables')).status, 401);
  assert.equal((await call('POST', '/menu/items', { categoryId: 1, name: 'X', price: 1 }, 'luis')).status, 403);
  assert.equal((await call('POST', '/orders', { tableId: 1, guests: 1, items: [] }, 'carlos')).status, 403);
});

test('menú: lista, crea y agota platillos (gerente)', async () => {
  const cats = await call('GET', '/menu/categories', undefined, 'luis');
  assert.equal(cats.body.length, 4);
  const tacos = await call('GET', '/menu/items?category=1', undefined, 'luis');
  assert.equal(tacos.body.length, 5);
  const nuevo = await call('POST', '/menu/items', { categoryId: 1, name: 'Taco de lengua', price: 30 }, 'admin');
  assert.equal(nuevo.status, 201);
  const edit = await call('PATCH', `/menu/items/${nuevo.body.id}`, { available: false, price: 32 }, 'admin');
  assert.equal(edit.body.available, false);
  assert.equal(edit.body.price, 32);
  const pedido = await call('POST', '/orders', { tableId: 12, guests: 1, items: [{ menuItemId: nuevo.body.id, quantity: 1 }] }, 'luis');
  assert.equal(pedido.status, 400);
  assert.equal(pedido.body.error.code, 'item_unavailable');
});

test('flujo completo: orden → cocina → entrega → cuenta → pago dividido → corte', async () => {
  // Mesa 5: 3 tacos al pastor con nota + 1 horchata (ejemplo de la propuesta)
  const c = await call('POST', '/orders', {
    tableId: 5, guests: 2,
    items: [{ menuItemId: 12, quantity: 3, notes: 'sin piña' }, { menuItemId: 40, quantity: 1, notes: '' }],
  }, 'luis');
  assert.equal(c.status, 201);
  assert.equal(c.body.subtotal, 101);
  assert.equal(c.body.status, 'open');
  assert.equal(c.body.items[0].unitPrice, 22);
  const id = c.body.id;

  // La mesa 5 está ocupada y no se puede abrir otra orden (409)
  const mesas = await call('GET', '/tables', undefined, 'luis');
  assert.equal(mesas.body.find((m) => m.number === 5).status, 'occupied');
  const dup = await call('POST', '/orders', { tableId: 5, guests: 1, items: [{ menuItemId: 12, quantity: 1 }] }, 'luis');
  assert.equal(dup.status, 409);

  // Cocina la ve; no se puede pedir la cuenta todavía
  const cocina = await call('GET', '/orders?status=pending', undefined, 'carlos');
  assert.ok(cocina.body.some((o) => o.id === id));
  assert.equal((await call('POST', `/orders/${id}/billing`, undefined, 'luis')).body.error.code, 'kitchen_pending');

  // Transiciones y permisos por rol
  const [i1, i2] = c.body.items;
  assert.equal((await call('PATCH', `/orders/${id}/items/${i1.id}/status`, { status: 'ready' }, 'carlos')).status, 400);
  assert.equal((await call('PATCH', `/orders/${id}/items/${i1.id}/status`, { status: 'preparing' }, 'luis')).status, 403);
  for (const it of [i1, i2]) {
    assert.equal((await call('PATCH', `/orders/${id}/items/${it.id}/status`, { status: 'preparing' }, 'carlos')).status, 200);
    assert.equal((await call('PATCH', `/orders/${id}/items/${it.id}/status`, { status: 'ready' }, 'carlos')).status, 200);
  }
  assert.equal((await call('POST', `/orders/${id}/billing`, undefined, 'luis')).body.error.code, 'not_delivered');
  for (const it of [i1, i2]) {
    assert.equal((await call('PATCH', `/orders/${id}/items/${it.id}/status`, { status: 'delivered' }, 'luis')).status, 200);
  }

  // Pedir cuenta → mesa en "billing"
  const b = await call('POST', `/orders/${id}/billing`, undefined, 'luis');
  assert.equal(b.body.status, 'billing');
  assert.equal((await call('GET', '/tables', undefined, 'ana')).body.find((m) => m.number === 5).status, 'billing');

  // Caja: 10% de descuento + propina de $10 → 101 - 10.10 + 10 = 100.90
  const adj = await call('PATCH', `/orders/${id}`, { discountPct: 10, tip: 10 }, 'ana');
  assert.equal(adj.body.total, 100.9);

  // Pago dividido: tarjeta $50 y efectivo por el resto
  const p1 = await call('POST', `/orders/${id}/payments`, { method: 'card', amount: 50 }, 'ana');
  assert.equal(p1.status, 201);
  assert.equal(p1.body.orderStatus, 'billing');
  assert.equal(p1.body.balance, 50.9);
  assert.equal((await call('PATCH', `/orders/${id}`, { discountPct: 0 }, 'ana')).status, 409);
  assert.equal((await call('POST', `/orders/${id}/payments`, { method: 'cash', amount: 50.9, received: 20 }, 'ana')).body.error.code, 'insufficient_cash');
  assert.equal((await call('POST', `/orders/${id}/payments`, { method: 'card', amount: 999 }, 'ana')).body.error.code, 'amount_exceeds_balance');
  const p2 = await call('POST', `/orders/${id}/payments`, { method: 'cash', amount: 50.9, received: 100 }, 'ana');
  assert.equal(p2.body.change, 49.1);
  assert.equal(p2.body.orderStatus, 'closed');

  // La mesa queda libre y el corte lo refleja
  assert.equal((await call('GET', '/tables', undefined, 'luis')).body.find((m) => m.number === 5).status, 'free');
  const rep = await call('GET', '/reports/sales', undefined, 'admin');
  assert.equal(rep.body.orders, 1);
  assert.equal(rep.body.sales, 100.9);
  assert.equal(rep.body.tips, 10);
  assert.equal(rep.body.byMethod.card, 50);
  assert.equal(rep.body.byMethod.cash, 50.9);
  assert.equal(rep.body.topItems[0].name, 'Taco al pastor');
  assert.equal(rep.body.topItems[0].quantity, 3);
  assert.equal((await call('GET', '/reports/sales', undefined, 'luis')).status, 403);
});

test('cancelar platillos: exige motivo, y si no queda nada se cancela la orden y se libera la mesa', async () => {
  const c = await call('POST', '/orders', { tableId: 10, guests: 1, items: [{ menuItemId: 15, quantity: 2 }] }, 'luis');
  const id = c.body.id;
  const item = c.body.items[0].id;
  assert.equal((await call('DELETE', `/orders/${id}/items/${item}`, {}, 'luis')).status, 400);
  const del = await call('DELETE', `/orders/${id}/items/${item}`, { reason: 'Error de captura' }, 'luis');
  assert.equal(del.status, 200);
  assert.equal(del.body.status, 'cancelled');
  assert.equal(del.body.subtotal, 0);
  assert.equal((await call('GET', '/tables', undefined, 'luis')).body.find((m) => m.number === 10).status, 'free');
});

test('agregar platillos, reabrir cuenta y listar órdenes por mesero', async () => {
  const c = await call('POST', '/orders', { tableId: 7, guests: 4, items: [{ menuItemId: 13, quantity: 4 }] }, 'luis');
  const id = c.body.id;
  const add = await call('POST', `/orders/${id}/items`, { items: [{ menuItemId: 43, quantity: 2, notes: 'bien fría' }] }, 'luis');
  assert.equal(add.body.subtotal, 4 * 24 + 2 * 45);
  // Entregar todo, pedir cuenta y reabrir
  for (const it of add.body.items) {
    for (const s of ['preparing', 'ready']) await call('PATCH', `/orders/${id}/items/${it.id}/status`, { status: s }, 'carlos');
    await call('PATCH', `/orders/${id}/items/${it.id}/status`, { status: 'delivered' }, 'luis');
  }
  assert.equal((await call('POST', `/orders/${id}/billing`, undefined, 'luis')).body.status, 'billing');
  assert.equal((await call('POST', `/orders/${id}/items`, { items: [{ menuItemId: 12, quantity: 1 }] }, 'luis')).status, 409);
  assert.equal((await call('POST', `/orders/${id}/reopen`, undefined, 'luis')).body.status, 'open');
  const mias = await call('GET', '/orders?mine=true', undefined, 'luis');
  assert.ok(mias.body.every((o) => o.waiter.name === 'Luis Hernández'));
  assert.ok(mias.body.some((o) => o.id === id));
  // Sin filtro, el mesero también ve las mesas de sus compañeros.
  const carla = await call('POST', '/orders', { tableId: 8, guests: 2, items: [{ menuItemId: 41, quantity: 1 }] }, 'carla');
  const todas = await call('GET', '/orders', undefined, 'luis');
  assert.ok(todas.body.some((o) => o.id === carla.body.id));
});

test('usuarios: solo el gerente crea; usuario repetido es 409', async () => {
  const n = await call('POST', '/users', { name: 'Pedro Cocina', username: 'pedro', pin: '5678', role: 'cook' }, 'admin');
  assert.equal(n.status, 201);
  assert.equal((await call('POST', '/users', { name: 'Otro', username: 'pedro', pin: '5678', role: 'cook' }, 'admin')).status, 409);
  assert.equal((await call('POST', '/users', { name: 'X', username: 'xx1', pin: '12', role: 'cook' }, 'admin')).status, 400);
  assert.equal((await call('GET', '/users', undefined, 'luis')).status, 403);
  assert.equal((await call('POST', '/auth/login', { username: 'pedro', pin: '5678' })).status, 200);
});

test('errores con el formato { error: { code, message } }', async () => {
  const r = await call('GET', '/orders/99999', undefined, 'luis');
  assert.equal(r.status, 404);
  assert.ok(r.body.error.code && r.body.error.message);
  const nf = await call('GET', '/no-existe', undefined, 'luis');
  assert.equal(nf.status, 404);
});
