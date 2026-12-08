# BBV Restaurant · API REST

Backend de la app de comandas de Tacos Brothers. Implementa los endpoints de [`../docs/API.md`](../docs/API.md): login con JWT y roles, menú, mesas, órdenes, cocina, caja y reportes.

**Stack de esta entrega:** Node.js 22 + Express, SQLite (`node:sqlite`, incluido en Node) y JWT. El diseño de producción de la propuesta (NestJS + PostgreSQL + WebSockets) está en `docs/`; las rutas, los campos y las reglas son las mismas, así que migrar solo cambia la tecnología.

## Ejecutar

Requiere Node 22.5 o superior.

```bash
cd backend
npm install
npm start            # http://localhost:3000/api/v1
```

Variables opcionales: `PORT` (3000), `DB_FILE` (`bbv.db`), `JWT_SECRET` (cámbialo fuera de desarrollo).
La primera vez crea la base y carga los usuarios, las 12 mesas y el menú de demostración.

```bash
npm test             # 9 pruebas de integración
```

## Usuarios de prueba

| Usuario | PIN | Rol (`role`) |
| --- | --- | --- |
| luis | 1234 | `waiter` |
| carla | 2222 | `waiter` |
| carlos | 1111 | `cook` |
| ana | 4321 | `cashier` |
| admin | 0000 | `manager` |

## Probar con curl

```bash
TOKEN=$(curl -s -X POST localhost:3000/api/v1/auth/login \
  -H 'Content-Type: application/json' -d '{"username":"luis","pin":"1234"}' | node -pe 'JSON.parse(require("fs").readFileSync(0)).token')

curl -s localhost:3000/api/v1/menu/items?category=1 -H "Authorization: Bearer $TOKEN"

curl -s -X POST localhost:3000/api/v1/orders -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"tableId":5,"guests":2,"items":[{"menuItemId":12,"quantity":3,"notes":"sin piña"}]}'
```

## Endpoints (resumen)

| Método | Ruta | Rol |
| --- | --- | --- |
| POST | `/auth/login`, `/auth/refresh` | Todos |
| GET | `/menu/categories`, `/menu/items?category=` | Todos |
| POST / PATCH | `/menu/items`, `/menu/items/{id}` | Gerente |
| GET | `/tables` | Todos |
| POST | `/orders` | Mesero, Gerente |
| GET | `/orders?status=active\|pending\|open\|billing\|closed\|cancelled&mine=true` | Todos (`mine=true`: solo las del usuario) |
| GET | `/orders/{id}` | Todos |
| POST | `/orders/{id}/items` | Mesero, Gerente |
| PATCH | `/orders/{id}/items/{itemId}/status` | `preparing`/`ready`: Cocinero; `delivered`: Mesero |
| DELETE | `/orders/{id}/items/{itemId}` (body `{ "reason" }`) | Mesero, Gerente |
| POST | `/orders/{id}/billing`, `/orders/{id}/reopen` | Mesero, Gerente |
| PATCH | `/orders/{id}` (`discountPct`, `tip`) | Cajero, Gerente |
| POST | `/orders/{id}/payments` | Cajero, Gerente |
| GET | `/reports/sales?from=&to=` | Gerente, Cajero |
| GET / POST | `/users` | Gerente |

Errores: `{ "error": { "code", "message" } }` con 400, 401, 403, 404, 409 o 500.

## Pendiente

- **Tiempo real:** no hay WebSockets; las pantallas deben consultar (polling) `GET /orders?status=pending`.
- **Impresión térmica y respaldo en la nube:** fuera de esta entrega.
