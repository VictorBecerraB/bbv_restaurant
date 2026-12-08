# Especificación de la API · BBV API v1

REST sobre HTTPS, JSON, base `https://central.tacosbrothers.local/api/v1`. Tiempo real con WebSockets (Socket.IO). Documentación OpenAPI en `/api/docs`.

> **Estado:** la API está implementada en [`backend/`](../backend) (Node.js + Express + SQLite) con estas mismas rutas, reglas y formato de errores, y tiene pruebas de integración (`npm test`). La app Flutter está conectada: `OrdenStore` (`lib/services/orden_store.dart`) llama al endpoint de la tabla en cada acción mediante `ApiClient` (`lib/services/api_client.dart`). Los eventos en tiempo real (WebSockets) quedan pendientes: la app consulta `GET /tables`, `GET /menu/items` y `GET /orders?status=active` cada 3 segundos y genera los avisos comparando cada consulta con la anterior.

## Autenticación

Usuario y PIN de 4–6 dígitos → JWT (12 h) + refresh token. Cada petición lleva `Authorization: Bearer <token>`; la API valida el rol en cada endpoint (RBAC).

## Endpoints

| Método | Ruta | Descripción | Rol | Método en la app |
| --- | --- | --- | --- | --- |
| POST | `/auth/login` | Inicia sesión | Todos | `AuthService.login` |
| POST | `/auth/refresh` | Renueva el token | Todos | — |
| GET | `/menu/categories` | Categorías | Todos | `OrdenStore.categorias` |
| GET | `/menu/items?category={id}` | Platillos | Todos | `OrdenStore.platillosDe` |
| POST | `/menu/items` | Crea platillo | Gerente | — |
| PATCH | `/menu/items/{id}` | Precio / disponibilidad | Gerente | `OrdenStore.setDisponible` |
| GET | `/tables` | Mesas con estado | Mesero, Cajero | `OrdenStore.mesas` |
| POST | `/orders` | Crea orden | Mesero | `OrdenStore.crearOrden` |
| GET | `/orders?status=&mine=true` | Lista órdenes (`mine=true`: solo las del usuario) | Todos | `ordenesCocina`, `ordenesPorCobrar` |
| GET | `/orders/{id}` | Detalle | Todos | `ordenPorId` |
| POST | `/orders/{id}/items` | Agrega platillos | Mesero | `agregarItems` |
| PATCH | `/orders/{id}/items/{itemId}/status` | `preparing` / `ready` / `delivered` | Cocinero, Mesero | `cambiarEstadoItem` |
| DELETE | `/orders/{id}/items/{itemId}` | Cancela con motivo | Mesero, Gerente | `cancelarItem` |
| POST | `/orders/{id}/billing` | Pide la cuenta (mesa → por cobrar) | Mesero | `pedirCuenta` |
| POST | `/orders/{id}/payments` | Registra pago; cierra al saldar | Cajero | `registrarPago` |
| GET | `/reports/sales?from=&to=` | Ventas por día, platillo y mesero | Gerente | `resumenDelDia` |
| GET | `/users` · POST `/users` | Usuarios | Gerente | — |

`POST /orders/{id}/billing` y `POST /orders/{id}/reopen` se añadieron respecto a la propuesta: la app necesita pasos explícitos para que la mesa pase a "por cobrar" y para corregir una cuenta pedida por error. `PATCH /orders/{id}` (`discountPct`, `tip`) fija descuento y propina antes del primer pago.

### Crear orden

```json
POST /api/v1/orders
{ "tableId": 5, "guests": 2,
  "items": [ { "menuItemId": 12, "quantity": 3, "notes": "sin piña" },
             { "menuItemId": 40, "quantity": 1, "notes": "" } ] }
```

`201 Created`:

```json
{ "id": 1024, "tableId": 5, "waiter": { "id": 3, "name": "Luis" }, "status": "open",
  "items": [
    { "id": 1, "name": "Taco al pastor", "quantity": 3, "unitPrice": 22.00, "notes": "sin piña", "status": "pending" },
    { "id": 2, "name": "Agua de horchata", "quantity": 1, "unitPrice": 35.00, "notes": "", "status": "pending" } ],
  "subtotal": 101.00, "createdAt": "2026-11-11T14:32:05-06:00" }
```

### Registrar pago

```json
POST /api/v1/orders/1024/payments
{ "method": "cash", "amount": 101.00, "received": 120.00 }
```

Respuesta: `{ "paymentId": 7, "change": 19.00, "orderStatus": "closed", "balance": 0 }`. Para cuenta dividida se envían varios pagos; la orden se cierra cuando el saldo llega a 0. Descuento y propina se fijan con `PATCH /orders/{id}` (`discountPct`, `tip`) antes del primer pago.

## Reglas de negocio

| Regla | Código |
| --- | --- |
| La mesa ya tiene una orden activa | 409 |
| Platillo agotado o cantidad < 1 | 400 |
| Transiciones de platillo: `pending → preparing → ready → delivered` | 400 |
| Cancelar exige motivo; no se cancela un platillo entregado ni con la cuenta pedida | 409 |
| Pedir cuenta solo si cocina terminó y todo está entregado | 409 |
| Descuento 0–100 %, propina ≥ 0; no se cambian tras el primer pago | 400 / 409 |
| Pago ≤ saldo; en efectivo `received` ≥ `amount` | 400 |
| El precio se copia a `order_items.unit_price` al crear | — |

Códigos: 200, 201, 400, 401 (sin sesión), 403 (rol sin permiso), 404, 409, 500. Errores: `{ "error": { "code", "message" } }`.

## Eventos en tiempo real

| Evento | Lo escucha | Cuándo | Equivalente en la app |
| --- | --- | --- | --- |
| `order.created` | Cocina, Caja | Orden nueva | Aviso a cocina en `crearOrden` |
| `order.updated` | Cocina, Caja, Mesero | Se agregan/cancelan platillos | `agregarItems` |
| `item.status_changed` | Mesero, Caja | Platillo preparando/listo | Aviso al mesero en `cambiarEstadoItem` |
| `order.ready` | Mesero | Toda la orden lista | Aviso "orden completa" |
| `table.status_changed` | Todos | Mesa ocupada, por cobrar o libre | `OrdenStore.mesas` (derivado) |
| `menu.updated` | Mesero | Platillo agotado / precio | `setDisponible` |
