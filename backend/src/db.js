'use strict';
const { DatabaseSync } = require('node:sqlite');
const bcrypt = require('bcryptjs');

const SCHEMA = `
PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL, role TEXT NOT NULL CHECK (role IN ('waiter','cook','cashier','manager')),
  active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS tables (
  id INTEGER PRIMARY KEY AUTOINCREMENT, number INTEGER UNIQUE NOT NULL, zone TEXT NOT NULL,
  seats INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'free' CHECK (status IN ('free','occupied','billing')));
CREATE TABLE IF NOT EXISTS categories (
  id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, sort_order INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS menu_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT, category_id INTEGER NOT NULL REFERENCES categories(id),
  name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', price REAL NOT NULL CHECK (price >= 0),
  available INTEGER NOT NULL DEFAULT 1, image_url TEXT);
CREATE TABLE IF NOT EXISTS orders (
  id INTEGER PRIMARY KEY AUTOINCREMENT, table_id INTEGER NOT NULL REFERENCES tables(id),
  waiter_id INTEGER NOT NULL REFERENCES users(id), guests INTEGER NOT NULL CHECK (guests > 0),
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','billing','closed','cancelled')),
  subtotal REAL NOT NULL DEFAULT 0, discount_pct REAL NOT NULL DEFAULT 0, tip REAL NOT NULL DEFAULT 0,
  total REAL NOT NULL DEFAULT 0, created_at TEXT NOT NULL, closed_at TEXT);
CREATE UNIQUE INDEX IF NOT EXISTS one_active_order_per_table ON orders(table_id)
  WHERE status IN ('open','billing');
CREATE TABLE IF NOT EXISTS order_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT, order_id INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  menu_item_id INTEGER NOT NULL REFERENCES menu_items(id), quantity INTEGER NOT NULL CHECK (quantity > 0),
  unit_price REAL NOT NULL, notes TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','preparing','ready','delivered','cancelled')),
  cancel_reason TEXT);
CREATE TABLE IF NOT EXISTS payments (
  id INTEGER PRIMARY KEY AUTOINCREMENT, order_id INTEGER NOT NULL REFERENCES orders(id),
  method TEXT NOT NULL CHECK (method IN ('cash','card','transfer')), amount REAL NOT NULL CHECK (amount > 0),
  received REAL, change REAL, cashier_id INTEGER NOT NULL REFERENCES users(id), paid_at TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER REFERENCES users(id), action TEXT NOT NULL,
  entity TEXT NOT NULL, entity_id INTEGER, data_json TEXT, created_at TEXT NOT NULL);
`;

// Mismos datos de demostración que la app Flutter (lib/data/*.dart).
const USERS = [
  [1, 'Víctor Becerra', 'admin', '0000', 'manager'],
  [3, 'Luis Hernández', 'luis', '1234', 'waiter'],
  [4, 'Ana Ramírez', 'ana', '4321', 'cashier'],
  [5, 'Carla Méndez', 'carla', '2222', 'waiter'],
  [6, 'Carlos Pech', 'carlos', '1111', 'cook'],
];
const TABLES = [
  [1, 'Salón', 4], [2, 'Salón', 4], [3, 'Salón', 2], [4, 'Salón', 6], [5, 'Salón', 4], [6, 'Salón', 4],
  [7, 'Terraza', 4], [8, 'Terraza', 2], [9, 'Terraza', 6], [10, 'Barra', 1], [11, 'Barra', 1], [12, 'Barra', 1],
];
const CATEGORIES = [[1, 'Tacos'], [2, 'Quesadillas'], [3, 'Bebidas'], [4, 'Extras']];
const MENU = [
  [12, 1, 'Taco al pastor', 'Con piña, cebolla y cilantro', 22], [13, 1, 'Taco de cochinita', 'Cebolla morada encurtida', 24],
  [14, 1, 'Taco de bistec', 'Con cebolla y cilantro', 26], [15, 1, 'Taco de suadero', 'Bien dorado', 24],
  [16, 1, 'Taco de campechano', 'Bistec con chorizo', 28],
  [20, 2, 'Quesadilla de queso', 'Tortilla de harina, queso Oaxaca', 45], [21, 2, 'Quesadilla de pastor', 'Con queso y carne al pastor', 62],
  [22, 2, 'Quesadilla de champiñón', 'Con queso y epazote', 55],
  [40, 3, 'Agua de horchata', 'Vaso grande', 35], [41, 3, 'Agua de jamaica', 'Vaso grande', 35],
  [42, 3, 'Refresco', 'Botella 355 ml', 30], [43, 3, 'Cerveza', 'Botella 355 ml', 45],
  [50, 4, 'Guacamole', 'Porción para compartir', 55], [51, 4, 'Orden de frijoles', 'Charros', 30],
  [52, 4, 'Cebollitas asadas', 'Orden de 4', 28], [53, 4, 'Queso fundido', 'Con chorizo', 70],
];

/** Abre (o crea) la base y, si está vacía, carga los datos de demostración. */
function openDb(file = ':memory:') {
  const db = new DatabaseSync(file);
  db.exec(SCHEMA);
  const vacia = db.prepare('SELECT COUNT(*) AS n FROM users').get().n === 0;
  if (vacia) {
    const u = db.prepare('INSERT INTO users (id, name, username, pin_hash, role) VALUES (?,?,?,?,?)');
    for (const [id, name, username, pin, role] of USERS) u.run(id, name, username, bcrypt.hashSync(pin, 8), role);
    const t = db.prepare('INSERT INTO tables (number, zone, seats) VALUES (?,?,?)');
    for (const [n, z, s] of TABLES) t.run(n, z, s);
    const c = db.prepare('INSERT INTO categories (id, name, sort_order) VALUES (?,?,?)');
    CATEGORIES.forEach(([id, name], i) => c.run(id, name, i));
    const m = db.prepare('INSERT INTO menu_items (id, category_id, name, description, price) VALUES (?,?,?,?,?)');
    for (const row of MENU) m.run(...row);
  }
  return db;
}

module.exports = { openDb };
