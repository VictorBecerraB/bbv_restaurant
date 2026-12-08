# BBV Restaurant · Tacos Brothers

App móvil en **Flutter** para tomar y administrar las órdenes de la taquería **Tacos Brothers**. Los meseros toman la orden en el celular y esta se envía por una **API REST** a la **computadora central** del restaurante, donde la ven cocina y caja.

> Entrega final: toma de órdenes, cocina (KDS), caja y notificaciones, conectadas a la API REST de [`backend/`](backend) (Node.js + Express + SQLite). Índice de entregables en [`docs/ENTREGA.md`](docs/ENTREGA.md).

## Repositorio (monorepo)

La app y el backend viven en este mismo repositorio, https://github.com/VictorBecerraB/bbv_restaurant:

| Carpeta | Qué contiene | Tecnología |
| --- | --- | --- |
| raíz (`lib/`, `test/`) | App Flutter: meseros, cocina, caja y gerente | Flutter 3 + Dart |
| [`backend/`](backend) | API REST y base de datos | Node.js + Express + SQLite, JWT |
| [`docs/`](docs) | Especificación de la API y la base, manual de usuario, mockups y propuesta | Markdown y PDF |

Así, un solo `git clone` trae todo, y los cambios de la API y de la app que van juntos entran en el mismo commit.

## Pantallas

| Pantalla | Rol | Estado |
| --- | --- | --- |
| Inicio de sesión (usuario + PIN) | Todos | ✅ |
| Mapa de mesas con resumen, filtro por zona y detalle | Mesero, Cajero, Gerente | ✅ |
| Tomar orden: categorías, búsqueda, cantidades y notas | Mesero, Gerente | ✅ |
| Resumen y envío a cocina (o agregar a orden abierta) | Mesero, Gerente | ✅ |
| Detalle de orden: entregar, cancelar con motivo, pedir cuenta | Mesero, Gerente | ✅ |
| Mis órdenes y notificaciones | Mesero, Gerente | ✅ |
| Cocina (KDS) con semáforo de espera | Cocinero, Gerente | ✅ |
| Caja: cobro, propina, descuento, dividir cuenta, ticket y corte | Cajero, Gerente | ✅ |
| Disponibilidad del menú | Gerente | ✅ |

Los mockups están en [`docs/mockups`](docs/mockups), la propuesta en [`docs/Propuesta_BBV_Restaurant.pdf`](docs/Propuesta_BBV_Restaurant.pdf) y la guía de uso en [`docs/MANUAL_DE_USUARIO.md`](docs/MANUAL_DE_USUARIO.md).

## Usuarios de prueba

| Usuario | PIN | Rol |
| --- | --- | --- |
| luis | 1234 | Mesero |
| carla | 2222 | Mesera |
| carlos | 1111 | Cocinero |
| ana | 4321 | Cajera |
| admin | 0000 | Gerente |

La app habla con la API mediante `ApiClient` (`lib/services/api_client.dart`). `OrdenStore` (`lib/services/orden_store.dart`) llama a un endpoint de [`docs/API.md`](docs/API.md) por cada acción y vuelve a consultar mesas, menú y órdenes cada 3 segundos, así que lo que hace un mesero lo ven cocina y caja en otros dispositivos. Los avisos (platillo listo, cuenta solicitada, nueva orden) se generan comparando cada consulta con la anterior.

También tiene un **modo demo** sin servidor (`--dart-define=DEMO=true`): las mismas reglas en memoria, con órdenes de ejemplo. Es el que usan las pruebas de pantallas.

## Cómo ejecutarla

Requisitos: Flutter 3.10 o superior y Node.js 22.5 o superior.

**1. Levanta la API** (en una terminal aparte; se queda corriendo):

```bash
cd backend
npm install
npm start               # http://localhost:3000/api/v1
```

**2. Corre la app:**

```bash
git clone https://github.com/VictorBecerraB/bbv_restaurant.git
cd bbv_restaurant
flutter pub get
flutter run -d chrome
```

Otra dirección del servidor (por ejemplo, un celular en la misma red, o `10.0.2.2` en el emulador de Android):

```bash
flutter run --dart-define=API_URL=http://192.168.1.50:3000/api/v1
```

Sin servidor: `flutter run -d chrome --dart-define=DEMO=true`.

Pruebas:

```bash
flutter test            # incluye pruebas de punta a punta contra la API (requieren Node y npm install en backend/)
cd backend && npm test  # pruebas de la API
```

## Estructura

```
lib/
├── main.dart                   # rutas /login y /home; provee el OrdenStore
├── theme/app_theme.dart        # colores y tema de Tacos Brothers
├── models/                     # Usuario, Mesa, Categoria/Platillo, Orden/ItemOrden/Pago
├── data/                       # mesas y menú de demostración
├── services/
│   ├── api_client.dart         # cliente HTTP de la API (token JWT y errores)
│   ├── auth_service.dart       # login contra la API (o usuarios demo)
│   ├── orden_store.dart        # estado y acciones: llama a la API y la consulta cada 3 s
│   └── store_scope.dart        # InheritedNotifier que expone el store
├── screens/                    # login, home, tomar orden, resumen, detalle, órdenes,
│                               # notificaciones, cocina, caja, cobro, corte, menú admin
├── widgets/                    # MesaCard, StatCard, CantidadStepper, EtiquetaEstado
└── utils/formato.dart
test/                           # pruebas del store, de los flujos por rol y de punta a punta con la API
backend/
├── src/app.js                  # rutas, reglas de negocio y permisos por rol
├── src/db.js                   # esquema SQLite y datos de demostración
├── src/server.js               # arranque (PORT, DB_FILE, JWT_SECRET)
└── test/api.test.js            # pruebas de integración de la API
docs/                           # API, base de datos, manual de usuario, mockups, propuesta
```

## Arquitectura (resumen)

Implementado en esta entrega:

- **App móvil:** Flutter 3 + Dart. Cocina y caja usan la misma app según el rol.
- **API:** Node.js + Express, REST con JWT y permisos por rol (`backend/`).
- **Base de datos:** SQLite (`node:sqlite`, incluido en Node).
- **Tiempo real:** la app consulta la API cada 3 segundos.

Diseñado para producción (ver la propuesta y `docs/`): NestJS, PostgreSQL 16, WebSockets (Socket.IO) y un cliente Flutter Desktop para cocina y caja. Las rutas y reglas de la API son las mismas, así que migrar solo cambia la tecnología.

Equipo: Víctor Becerra Benavides.
