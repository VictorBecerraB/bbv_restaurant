# Base de datos · PostgreSQL 16 (versión 1)

> El esquema de abajo es el diseño de producción. El backend de esta entrega (`backend/`) usa SQLite con las mismas tablas y columnas (`backend/src/db.js`), para que se ejecute sin instalar un servidor de base de datos.

Ocho tablas. Cada orden pertenece a una mesa y a un mesero; cada platillo de la orden guarda su propio estado para que cocina avance por partes. En la app móvil, una base SQLite local (drift) guardará el menú y las órdenes pendientes de enviar.

```mermaid
erDiagram
  users ||--o{ orders : "atiende"
  tables ||--o{ orders : "ocupa"
  orders ||--|{ order_items : "contiene"
  orders ||--o{ payments : "se paga con"
  categories ||--o{ menu_items : "agrupa"
  menu_items ||--o{ order_items : "se pide como"
  users ||--o{ payments : "cobra"
  users ||--o{ audit_log : "genera"
```

## Tablas

| Tabla | Campos clave | Relaciones |
| --- | --- | --- |
| `users` | id, name, username, pin_hash, role (`waiter`, `cook`, `cashier`, `manager`), active | 1 usuario → N órdenes |
| `tables` | id, number, zone, seats, status (`free`, `occupied`, `billing`) | 1 mesa → N órdenes |
| `categories` | id, name, sort_order | 1 categoría → N platillos |
| `menu_items` | id, category_id, name, description, price, available, image_url | N → 1 categoría |
| `orders` | id, table_id, waiter_id, guests, status (`open`, `billing`, `closed`, `cancelled`), subtotal, discount_pct, tip, total, created_at, closed_at | 1 → N order_items, N payments |
| `order_items` | id, order_id, menu_item_id, quantity, unit_price, notes, status (`pending`, `preparing`, `ready`, `delivered`, `cancelled`), cancel_reason | N → 1 orden, N → 1 platillo |
| `payments` | id, order_id, method (`cash`, `card`, `transfer`), amount, received, change, cashier_id, paid_at | N → 1 orden (cuenta dividida) |
| `audit_log` | id, user_id, action, entity, entity_id, data_json, created_at | Cancelaciones, descuentos, cambios de precio |

Cambios respecto a la propuesta: `orders.status` incluye `billing` (cuenta pedida) y se agrega `orders.discount_pct`, necesarios para la caja implementada.

## Correspondencia con la app

| Tabla | Clase Dart |
| --- | --- |
| `users` | `Usuario`, `Rol` |
| `tables` | `Mesa`, `EstadoMesa` |
| `categories`, `menu_items` | `Categoria`, `Platillo` |
| `orders`, `order_items` | `Orden`, `ItemOrden`, `EstadoOrden`, `EstadoItem` |
| `payments` | `Pago`, `MetodoPago` |

## Esquema SQL

```sql
CREATE TYPE user_role AS ENUM ('waiter','cook','cashier','manager');
CREATE TYPE table_status AS ENUM ('free','occupied','billing');
CREATE TYPE order_status AS ENUM ('open','billing','closed','cancelled');
CREATE TYPE item_status AS ENUM ('pending','preparing','ready','delivered','cancelled');
CREATE TYPE pay_method AS ENUM ('cash','card','transfer');

CREATE TABLE users (
  id SERIAL PRIMARY KEY, name TEXT NOT NULL, username TEXT UNIQUE NOT NULL,
  pin_hash TEXT NOT NULL, role user_role NOT NULL, active BOOLEAN NOT NULL DEFAULT TRUE);

CREATE TABLE tables (
  id SERIAL PRIMARY KEY, number INT UNIQUE NOT NULL, zone TEXT NOT NULL,
  seats INT NOT NULL, status table_status NOT NULL DEFAULT 'free');

CREATE TABLE categories (
  id SERIAL PRIMARY KEY, name TEXT NOT NULL, sort_order INT NOT NULL DEFAULT 0);

CREATE TABLE menu_items (
  id SERIAL PRIMARY KEY, category_id INT NOT NULL REFERENCES categories(id),
  name TEXT NOT NULL, description TEXT, price NUMERIC(10,2) NOT NULL CHECK (price >= 0),
  available BOOLEAN NOT NULL DEFAULT TRUE, image_url TEXT);

CREATE TABLE orders (
  id SERIAL PRIMARY KEY, table_id INT NOT NULL REFERENCES tables(id),
  waiter_id INT NOT NULL REFERENCES users(id), guests INT NOT NULL CHECK (guests > 0),
  status order_status NOT NULL DEFAULT 'open',
  subtotal NUMERIC(10,2) NOT NULL DEFAULT 0, discount_pct NUMERIC(5,2) NOT NULL DEFAULT 0,
  tip NUMERIC(10,2) NOT NULL DEFAULT 0, total NUMERIC(10,2) NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(), closed_at TIMESTAMPTZ);
CREATE UNIQUE INDEX one_active_order_per_table ON orders(table_id)
  WHERE status IN ('open','billing');

CREATE TABLE order_items (
  id SERIAL PRIMARY KEY, order_id INT NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  menu_item_id INT NOT NULL REFERENCES menu_items(id), quantity INT NOT NULL CHECK (quantity > 0),
  unit_price NUMERIC(10,2) NOT NULL, notes TEXT NOT NULL DEFAULT '',
  status item_status NOT NULL DEFAULT 'pending', cancel_reason TEXT);

CREATE TABLE payments (
  id SERIAL PRIMARY KEY, order_id INT NOT NULL REFERENCES orders(id),
  method pay_method NOT NULL, amount NUMERIC(10,2) NOT NULL CHECK (amount > 0),
  received NUMERIC(10,2), change NUMERIC(10,2), cashier_id INT NOT NULL REFERENCES users(id),
  paid_at TIMESTAMPTZ NOT NULL DEFAULT now());

CREATE TABLE audit_log (
  id SERIAL PRIMARY KEY, user_id INT REFERENCES users(id), action TEXT NOT NULL,
  entity TEXT NOT NULL, entity_id INT, data_json JSONB, created_at TIMESTAMPTZ NOT NULL DEFAULT now());
```

El índice único parcial `one_active_order_per_table` hace cumplir en la base la regla "una mesa, una orden activa" (el 409 de la API).
