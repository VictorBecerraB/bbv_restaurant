'use strict';
const express = require('express');
const jwt = require('jsonwebtoken');
const bcrypt = require('bcryptjs');

class HttpError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}
const bad = (code, msg) => new HttpError(400, code, msg);
const conflict = (code, msg) => new HttpError(409, code, msg);
const notFound = (msg) => new HttpError(404, 'not_found', msg);

const r2 = (v) => Math.round((v + Number.EPSILON) * 100) / 100;
const ROLES = ['waiter', 'cook', 'cashier', 'manager'];
const METHODS = ['cash', 'card', 'transfer'];
const NEXT_ITEM = { pending: 'preparing', preparing: 'ready', ready: 'delivered' };
const ITEM_LABEL = {
  pending: 'Pendiente', preparing: 'En preparación', ready: 'Listo', delivered: 'Entregado', cancelled: 'Cancelado',
};

function toInt(v, name) {
  const n = Number(v);
  if (!Number.isInteger(n)) throw bad('invalid_data', `${name} debe ser un entero`);
  return n;
}

function createApp(db, { jwtSecret = 'dev-secret-cambiar', now = () => new Date() } = {}) {
  const app = express();
  app.use(express.json());
  // CORS abierto para desarrollo (la app Flutter en Chrome vive en otro puerto).
  app.use((req, res, next) => {
    res.set({
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
      'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS',
    });
    if (req.method === 'OPTIONS') return res.sendStatus(204);
    next();
  });

  // ───────────── helpers de base de datos ─────────────
  const tx = (fn) => {
    db.exec('BEGIN');
    try {
      const out = fn();
      db.exec('COMMIT');
      return out;
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
  };
  const audit = (userId, action, entity, entityId, data) =>
    db.prepare('INSERT INTO audit_log (user_id, action, entity, entity_id, data_json, created_at) VALUES (?,?,?,?,?,?)')
      .run(userId, action, entity, entityId, JSON.stringify(data ?? {}), now().toISOString());

  function getOrder(id) {
    const o = db.prepare('SELECT * FROM orders WHERE id = ?').get(id);
    if (!o) throw notFound('La orden no existe');
    return o;
  }
  function getItem(orderId, itemId) {
    const i = db.prepare('SELECT * FROM order_items WHERE id = ? AND order_id = ?').get(itemId, orderId);
    if (!i) throw notFound('El platillo no existe en la orden');
    return i;
  }
  const isActive = (o) => o.status === 'open' || o.status === 'billing';
  function activeOrder(id) {
    const o = getOrder(id);
    if (!isActive(o)) throw conflict('order_closed', 'La orden ya está cerrada');
    return o;
  }
  const paidOf = (orderId) =>
    r2(db.prepare('SELECT COALESCE(SUM(amount),0) AS s FROM payments WHERE order_id = ?').get(orderId).s);

  function recalc(orderId) {
    const o = getOrder(orderId);
    const sub = r2(db.prepare(
      "SELECT COALESCE(SUM(quantity * unit_price),0) AS s FROM order_items WHERE order_id = ? AND status != 'cancelled'",
    ).get(orderId).s);
    const total = r2(sub - r2((sub * o.discount_pct) / 100) + o.tip);
    db.prepare('UPDATE orders SET subtotal = ?, total = ? WHERE id = ?').run(sub, total, orderId);
  }
  function syncTable(tableId) {
    const o = db.prepare("SELECT status FROM orders WHERE table_id = ? AND status IN ('open','billing')").get(tableId);
    const st = !o ? 'free' : o.status === 'billing' ? 'billing' : 'occupied';
    db.prepare('UPDATE tables SET status = ? WHERE id = ?').run(st, tableId);
  }

  function orderJson(id) {
    const o = getOrder(id);
    const waiter = db.prepare('SELECT id, name FROM users WHERE id = ?').get(o.waiter_id);
    const table = db.prepare('SELECT number FROM tables WHERE id = ?').get(o.table_id);
    const items = db.prepare(
      `SELECT oi.*, mi.name FROM order_items oi JOIN menu_items mi ON mi.id = oi.menu_item_id
       WHERE oi.order_id = ? ORDER BY oi.id`,
    ).all(id).map((i) => ({
      id: i.id, menuItemId: i.menu_item_id, name: i.name, quantity: i.quantity, unitPrice: i.unit_price,
      notes: i.notes, status: i.status, cancelReason: i.cancel_reason,
    }));
    const payments = db.prepare('SELECT * FROM payments WHERE order_id = ? ORDER BY id').all(id).map((p) => ({
      id: p.id, method: p.method, amount: p.amount, received: p.received, change: p.change,
      cashierId: p.cashier_id, paidAt: p.paid_at,
    }));
    const paid = paidOf(id);
    return {
      id: o.id, tableId: o.table_id, tableNumber: table.number, waiter, status: o.status, guests: o.guests,
      items, subtotal: o.subtotal, discountPct: o.discount_pct, discount: r2((o.subtotal * o.discount_pct) / 100),
      tip: o.tip, total: o.total, paid, balance: Math.max(0, r2(o.total - paid)), payments,
      createdAt: o.created_at, closedAt: o.closed_at,
    };
  }

  // ───────────── autenticación ─────────────
  const sign = (u, type, expiresIn) => jwt.sign({ sub: u.id, role: u.role, type }, jwtSecret, { expiresIn });
  const userJson = (u) => ({ id: u.id, name: u.name, username: u.username, role: u.role });

  function auth(...roles) {
    return (req, _res, next) => {
      const h = req.headers.authorization || '';
      if (!h.startsWith('Bearer ')) return next(new HttpError(401, 'unauthorized', 'Inicia sesión primero'));
      let p;
      try {
        p = jwt.verify(h.slice(7), jwtSecret);
      } catch {
        return next(new HttpError(401, 'unauthorized', 'Sesión inválida o vencida'));
      }
      if (p.type !== 'access') return next(new HttpError(401, 'unauthorized', 'Token inválido'));
      const u = db.prepare('SELECT * FROM users WHERE id = ? AND active = 1').get(p.sub);
      if (!u) return next(new HttpError(401, 'unauthorized', 'Usuario inactivo'));
      if (roles.length && !roles.includes(u.role)) {
        return next(new HttpError(403, 'forbidden', 'Tu rol no tiene permiso para esta acción'));
      }
      req.user = u;
      next();
    };
  }
  const h = (fn) => (req, res, next) => {
    try {
      fn(req, res);
    } catch (e) {
      next(e);
    }
  };

  app.get('/api/v1/health', (_req, res) => res.json({ ok: true }));

  app.post('/api/v1/auth/login', h((req, res) => {
    const { username, pin } = req.body || {};
    if (typeof username !== 'string' || typeof pin !== 'string' || !/^\d{4,6}$/.test(pin)) {
      throw bad('invalid_data', 'Usuario y PIN (4 a 6 dígitos) son obligatorios');
    }
    const u = db.prepare('SELECT * FROM users WHERE username = ? AND active = 1').get(username.trim().toLowerCase());
    if (!u || !bcrypt.compareSync(pin, u.pin_hash)) throw new HttpError(401, 'invalid_credentials', 'Usuario o PIN incorrectos');
    res.json({ token: sign(u, 'access', '12h'), refreshToken: sign(u, 'refresh', '7d'), user: userJson(u) });
  }));

  app.post('/api/v1/auth/refresh', h((req, res) => {
    let p;
    try {
      p = jwt.verify(String((req.body || {}).refreshToken || ''), jwtSecret);
    } catch {
      throw new HttpError(401, 'unauthorized', 'Refresh token inválido o vencido');
    }
    const u = db.prepare('SELECT * FROM users WHERE id = ? AND active = 1').get(p.sub);
    if (p.type !== 'refresh' || !u) throw new HttpError(401, 'unauthorized', 'Refresh token inválido');
    res.json({ token: sign(u, 'access', '12h') });
  }));

  // ───────────── menú ─────────────
  const itemJson = (m) => ({
    id: m.id, categoryId: m.category_id, name: m.name, description: m.description, price: m.price,
    available: !!m.available, imageUrl: m.image_url,
  });

  app.get('/api/v1/menu/categories', auth(), h((_req, res) => {
    res.json(db.prepare('SELECT * FROM categories ORDER BY sort_order, id').all()
      .map((c) => ({ id: c.id, name: c.name, sortOrder: c.sort_order })));
  }));

  app.get('/api/v1/menu/items', auth(), h((req, res) => {
    const rows = req.query.category
      ? db.prepare('SELECT * FROM menu_items WHERE category_id = ? ORDER BY id').all(toInt(req.query.category, 'category'))
      : db.prepare('SELECT * FROM menu_items ORDER BY id').all();
    res.json(rows.map(itemJson));
  }));

  app.post('/api/v1/menu/items', auth('manager'), h((req, res) => {
    const { categoryId, name, description = '', price, available = true } = req.body || {};
    if (!db.prepare('SELECT 1 FROM categories WHERE id = ?').get(categoryId)) throw bad('invalid_data', 'La categoría no existe');
    if (typeof name !== 'string' || !name.trim()) throw bad('invalid_data', 'El nombre es obligatorio');
    if (typeof price !== 'number' || price < 0) throw bad('invalid_data', 'El precio debe ser un número mayor o igual a 0');
    const r = db.prepare('INSERT INTO menu_items (category_id, name, description, price, available) VALUES (?,?,?,?,?)')
      .run(categoryId, name.trim(), String(description), r2(price), available ? 1 : 0);
    res.status(201).json(itemJson(db.prepare('SELECT * FROM menu_items WHERE id = ?').get(Number(r.lastInsertRowid))));
  }));

  app.patch('/api/v1/menu/items/:id', auth('manager'), h((req, res) => {
    const id = toInt(req.params.id, 'id');
    const m = db.prepare('SELECT * FROM menu_items WHERE id = ?').get(id);
    if (!m) throw notFound('El platillo no existe');
    const { price, available, name, description } = req.body || {};
    if (price !== undefined && (typeof price !== 'number' || price < 0)) throw bad('invalid_data', 'Precio inválido');
    db.prepare('UPDATE menu_items SET price = ?, available = ?, name = ?, description = ? WHERE id = ?').run(
      price === undefined ? m.price : r2(price),
      available === undefined ? m.available : available ? 1 : 0,
      name === undefined ? m.name : String(name),
      description === undefined ? m.description : String(description),
      id,
    );
    if (price !== undefined && r2(price) !== m.price) audit(req.user.id, 'price_change', 'menu_item', id, { from: m.price, to: r2(price) });
    res.json(itemJson(db.prepare('SELECT * FROM menu_items WHERE id = ?').get(id)));
  }));

  // ───────────── mesas ─────────────
  app.get('/api/v1/tables', auth(), h((_req, res) => {
    const rows = db.prepare('SELECT * FROM tables ORDER BY number').all();
    res.json(rows.map((t) => {
      const o = db.prepare("SELECT * FROM orders WHERE table_id = ? AND status IN ('open','billing')").get(t.id);
      const base = { id: t.id, number: t.number, zone: t.zone, seats: t.seats, status: t.status };
      if (!o) return base;
      const w = db.prepare('SELECT name FROM users WHERE id = ?').get(o.waiter_id);
      return {
        ...base, orderId: o.id, guests: o.guests, waiter: w.name, total: o.total,
        minutes: Math.max(0, Math.floor((now() - new Date(o.created_at)) / 60000)),
      };
    }));
  }));

  // ───────────── órdenes ─────────────
  function parseLines(items) {
    if (!Array.isArray(items) || items.length === 0) throw bad('invalid_data', 'Agrega al menos un platillo');
    return items.map((l) => {
      const menuItemId = toInt(l && l.menuItemId, 'menuItemId');
      const quantity = toInt(l && l.quantity, 'quantity');
      if (quantity < 1 || quantity > 50) throw bad('invalid_data', 'La cantidad debe estar entre 1 y 50');
      const m = db.prepare('SELECT * FROM menu_items WHERE id = ?').get(menuItemId);
      if (!m) throw bad('invalid_data', `El platillo ${menuItemId} no existe`);
      if (!m.available) throw bad('item_unavailable', `${m.name} ya no está disponible`);
      return { m, quantity, notes: typeof l.notes === 'string' ? l.notes.trim().slice(0, 80) : '' };
    });
  }
  const insertLines = (orderId, lines) => {
    const ins = db.prepare('INSERT INTO order_items (order_id, menu_item_id, quantity, unit_price, notes) VALUES (?,?,?,?,?)');
    // unit_price se copia: un cambio de precio del menú no altera cuentas abiertas.
    for (const l of lines) ins.run(orderId, l.m.id, l.quantity, l.m.price, l.notes);
  };

  app.post('/api/v1/orders', auth('waiter', 'manager'), h((req, res) => {
    const { tableId, guests, items } = req.body || {};
    const table = db.prepare('SELECT * FROM tables WHERE id = ?').get(toInt(tableId, 'tableId'));
    if (!table) throw notFound('La mesa no existe');
    const g = toInt(guests, 'guests');
    if (g < 1) throw bad('invalid_data', 'Indica cuántos comensales son');
    const lines = parseLines(items);
    const id = tx(() => {
      if (db.prepare("SELECT 1 FROM orders WHERE table_id = ? AND status IN ('open','billing')").get(table.id)) {
        throw conflict('table_busy', `La mesa ${table.number} ya tiene una orden abierta`);
      }
      const r = db.prepare('INSERT INTO orders (table_id, waiter_id, guests, created_at) VALUES (?,?,?,?)')
        .run(table.id, req.user.id, g, now().toISOString());
      const oid = Number(r.lastInsertRowid);
      insertLines(oid, lines);
      recalc(oid);
      syncTable(table.id);
      return oid;
    });
    res.status(201).json(orderJson(id));
  }));

  app.get('/api/v1/orders', auth(), h((req, res) => {
    const status = req.query.status || 'active';
    let sql = 'SELECT id FROM orders';
    const args = [];
    if (status === 'active') sql += " WHERE status IN ('open','billing')";
    else if (status === 'pending') {
      // Comandas de cocina: algún platillo pendiente, en preparación o listo sin entregar.
      sql += " WHERE status IN ('open','billing') AND id IN (SELECT order_id FROM order_items WHERE status IN ('pending','preparing','ready'))";
    } else if (['open', 'billing', 'closed', 'cancelled'].includes(status)) {
      sql += ' WHERE status = ?';
      args.push(status);
    } else throw bad('invalid_data', 'status inválido');
    // Todos ven todas las órdenes (el mapa de mesas es compartido); con
    // ?mine=true el mesero obtiene solo las suyas ("Mis órdenes").
    if (req.query.mine === 'true') {
      sql += (sql.includes('WHERE') ? ' AND' : ' WHERE') + ' waiter_id = ?';
      args.push(req.user.id);
    }
    sql += ' ORDER BY created_at, id';
    res.json(db.prepare(sql).all(...args).map((r) => orderJson(r.id)));
  }));

  app.get('/api/v1/orders/:id', auth(), h((req, res) => {
    res.json(orderJson(getOrder(toInt(req.params.id, 'id')).id));
  }));

  app.post('/api/v1/orders/:id/items', auth('waiter', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    if (o.status !== 'open') throw conflict('billing_requested', 'La cuenta ya se pidió; reabre la orden para agregar platillos');
    const lines = parseLines((req.body || {}).items);
    tx(() => {
      insertLines(o.id, lines);
      recalc(o.id);
    });
    res.status(201).json(orderJson(o.id));
  }));

  app.patch('/api/v1/orders/:id/items/:itemId/status', auth('cook', 'waiter', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    const it = getItem(o.id, toInt(req.params.itemId, 'itemId'));
    const next = (req.body || {}).status;
    if (NEXT_ITEM[it.status] !== next) throw bad('invalid_transition', `No se puede pasar de "${ITEM_LABEL[it.status]}" a "${ITEM_LABEL[next] || next}"`);
    const kitchen = next === 'preparing' || next === 'ready';
    const allowed = kitchen ? ['cook', 'manager'] : ['waiter', 'manager'];
    if (!allowed.includes(req.user.role)) throw new HttpError(403, 'forbidden', 'Tu rol no puede hacer este cambio de estado');
    db.prepare('UPDATE order_items SET status = ? WHERE id = ?').run(next, it.id);
    res.json(orderJson(o.id));
  }));

  app.delete('/api/v1/orders/:id/items/:itemId', auth('waiter', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    const it = getItem(o.id, toInt(req.params.itemId, 'itemId'));
    const reason = String((req.body || {}).reason || '').trim();
    if (o.status !== 'open') throw conflict('billing_requested', 'No se puede cancelar: la cuenta ya se pidió');
    if (!reason) throw bad('invalid_data', 'Escribe el motivo de la cancelación');
    if (it.status === 'cancelled') throw conflict('already_cancelled', 'El platillo ya estaba cancelado');
    if (it.status === 'delivered') throw conflict('already_delivered', 'El platillo ya se entregó; pide al gerente que lo ajuste');
    tx(() => {
      db.prepare("UPDATE order_items SET status = 'cancelled', cancel_reason = ? WHERE id = ?").run(reason, it.id);
      const left = db.prepare("SELECT COUNT(*) AS n FROM order_items WHERE order_id = ? AND status != 'cancelled'").get(o.id).n;
      if (left === 0) {
        db.prepare("UPDATE orders SET status = 'cancelled', closed_at = ? WHERE id = ?").run(now().toISOString(), o.id);
      }
      recalc(o.id);
      syncTable(o.table_id);
      audit(req.user.id, 'cancel_item', 'order_item', it.id, { orderId: o.id, reason });
    });
    res.json(orderJson(o.id));
  }));

  app.post('/api/v1/orders/:id/billing', auth('waiter', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    if (o.status !== 'open') throw conflict('already_billing', 'La cuenta ya fue solicitada');
    const st = db.prepare("SELECT status FROM order_items WHERE order_id = ? AND status != 'cancelled'").all(o.id).map((r) => r.status);
    if (st.some((s) => s === 'pending' || s === 'preparing')) throw conflict('kitchen_pending', 'Aún hay platillos en cocina');
    if (st.some((s) => s === 'ready')) throw conflict('not_delivered', 'Marca como entregados los platillos listos antes de pedir la cuenta');
    tx(() => {
      db.prepare("UPDATE orders SET status = 'billing' WHERE id = ?").run(o.id);
      syncTable(o.table_id);
    });
    res.json(orderJson(o.id));
  }));

  app.post('/api/v1/orders/:id/reopen', auth('waiter', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    if (o.status !== 'billing') throw conflict('not_billing', 'La orden no está por cobrar');
    if (paidOf(o.id) > 0) throw conflict('has_payments', 'Ya hay pagos registrados; termina de cobrar la cuenta');
    tx(() => {
      db.prepare("UPDATE orders SET status = 'open', discount_pct = 0, tip = 0 WHERE id = ?").run(o.id);
      recalc(o.id);
      syncTable(o.table_id);
    });
    res.json(orderJson(o.id));
  }));

  app.patch('/api/v1/orders/:id', auth('cashier', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    if (o.status !== 'billing') throw conflict('not_billing', 'Solo se puede ajustar una cuenta por cobrar');
    if (paidOf(o.id) > 0) throw conflict('has_payments', 'Ya hay pagos registrados; no se puede cambiar el descuento ni la propina');
    const { discountPct = o.discount_pct, tip = o.tip } = req.body || {};
    if (typeof discountPct !== 'number' || discountPct < 0 || discountPct > 100) throw bad('invalid_data', 'El descuento debe estar entre 0 y 100%');
    if (typeof tip !== 'number' || tip < 0) throw bad('invalid_data', 'La propina no puede ser negativa');
    tx(() => {
      db.prepare('UPDATE orders SET discount_pct = ?, tip = ? WHERE id = ?').run(discountPct, r2(tip), o.id);
      recalc(o.id);
      audit(req.user.id, 'adjust_bill', 'order', o.id, { discountPct, tip });
    });
    res.json(orderJson(o.id));
  }));

  app.post('/api/v1/orders/:id/payments', auth('cashier', 'manager'), h((req, res) => {
    const o = activeOrder(toInt(req.params.id, 'id'));
    if (o.status !== 'billing') throw conflict('not_billing', 'La cuenta no está lista para cobrarse');
    const { method, amount, received } = req.body || {};
    if (!METHODS.includes(method)) throw bad('invalid_data', 'Forma de pago inválida');
    if (typeof amount !== 'number' || r2(amount) <= 0) throw bad('invalid_data', 'El monto debe ser mayor a cero');
    const monto = r2(amount);
    const balance = r2(o.total - paidOf(o.id));
    if (monto > balance + 0.005) throw bad('amount_exceeds_balance', `El monto excede el saldo ($${balance.toFixed(2)})`);
    let change = null;
    let rec = null;
    if (method === 'cash') {
      if (typeof received !== 'number' || received + 0.005 < monto) throw bad('insufficient_cash', 'El efectivo recibido no cubre el monto');
      rec = received;
      change = r2(received - monto);
    }
    let paymentId;
    tx(() => {
      const r = db.prepare('INSERT INTO payments (order_id, method, amount, received, change, cashier_id, paid_at) VALUES (?,?,?,?,?,?,?)')
        .run(o.id, method, monto, rec, change, req.user.id, now().toISOString());
      paymentId = Number(r.lastInsertRowid);
      if (r2(balance - monto) <= 0.005) {
        db.prepare("UPDATE orders SET status = 'closed', closed_at = ? WHERE id = ?").run(now().toISOString(), o.id);
        syncTable(o.table_id);
      }
    });
    const order = orderJson(o.id);
    res.status(201).json({ paymentId, change: change ?? 0, orderStatus: order.status, balance: order.balance, order });
  }));

  // ───────────── reportes ─────────────
  app.get('/api/v1/reports/sales', auth('manager', 'cashier'), h((req, res) => {
    const hoy = now().toISOString().slice(0, 10);
    const from = String(req.query.from || hoy);
    const to = String(req.query.to || hoy);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(from) || !/^\d{4}-\d{2}-\d{2}$/.test(to)) throw bad('invalid_data', 'Usa fechas AAAA-MM-DD');
    const orders = db.prepare(
      "SELECT * FROM orders WHERE status = 'closed' AND substr(closed_at,1,10) BETWEEN ? AND ?",
    ).all(from, to);
    const ids = orders.map((o) => o.id);
    const inIds = ids.length ? ids.join(',') : 'NULL';
    const byMethod = { cash: 0, card: 0, transfer: 0 };
    for (const p of db.prepare(`SELECT method, SUM(amount) AS s FROM payments WHERE order_id IN (${inIds}) GROUP BY method`).all()) {
      byMethod[p.method] = r2(p.s);
    }
    res.json({
      from, to,
      orders: orders.length,
      sales: r2(orders.reduce((s, o) => s + o.total, 0)),
      tips: r2(orders.reduce((s, o) => s + o.tip, 0)),
      discounts: r2(orders.reduce((s, o) => s + r2((o.subtotal * o.discount_pct) / 100), 0)),
      byMethod,
      byWaiter: db.prepare(
        `SELECT u.name AS name, SUM(o.total) AS total FROM orders o JOIN users u ON u.id = o.waiter_id
         WHERE o.id IN (${inIds}) GROUP BY u.id ORDER BY total DESC`,
      ).all().map((r) => ({ name: r.name, total: r2(r.total) })),
      topItems: db.prepare(
        `SELECT mi.name AS name, SUM(oi.quantity) AS quantity FROM order_items oi JOIN menu_items mi ON mi.id = oi.menu_item_id
         WHERE oi.order_id IN (${inIds}) AND oi.status != 'cancelled' GROUP BY mi.id ORDER BY quantity DESC, name LIMIT 10`,
      ).all(),
    });
  }));

  // ───────────── usuarios ─────────────
  app.get('/api/v1/users', auth('manager'), h((_req, res) => {
    res.json(db.prepare('SELECT * FROM users ORDER BY id').all().map((u) => ({ ...userJson(u), active: !!u.active })));
  }));

  app.post('/api/v1/users', auth('manager'), h((req, res) => {
    const { name, username, pin, role } = req.body || {};
    if (typeof name !== 'string' || !name.trim()) throw bad('invalid_data', 'El nombre es obligatorio');
    if (typeof username !== 'string' || !/^[a-z0-9_]{3,20}$/.test(username.trim().toLowerCase())) throw bad('invalid_data', 'Usuario de 3 a 20 letras, números o _');
    if (typeof pin !== 'string' || !/^\d{4,6}$/.test(pin)) throw bad('invalid_data', 'El PIN debe tener de 4 a 6 dígitos');
    if (!ROLES.includes(role)) throw bad('invalid_data', `El rol debe ser uno de: ${ROLES.join(', ')}`);
    const uname = username.trim().toLowerCase();
    if (db.prepare('SELECT 1 FROM users WHERE username = ?').get(uname)) throw conflict('username_taken', 'Ese usuario ya existe');
    const r = db.prepare('INSERT INTO users (name, username, pin_hash, role) VALUES (?,?,?,?)')
      .run(name.trim(), uname, bcrypt.hashSync(pin, 8), role);
    res.status(201).json(userJson(db.prepare('SELECT * FROM users WHERE id = ?').get(Number(r.lastInsertRowid))));
  }));

  // ───────────── errores ─────────────
  app.use((_req, _res, next) => next(notFound('Ruta no encontrada')));
  // eslint-disable-next-line no-unused-vars
  app.use((err, _req, res, _next) => {
    if (err instanceof HttpError) return res.status(err.status).json({ error: { code: err.code, message: err.message } });
    if (err && err.type === 'entity.parse.failed') return res.status(400).json({ error: { code: 'invalid_json', message: 'JSON inválido' } });
    console.error(err);
    res.status(500).json({ error: { code: 'server_error', message: 'Error del servidor' } });
  });

  return app;
}

module.exports = { createApp };
