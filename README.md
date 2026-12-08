# BBV Restaurant · Tacos Brothers

App móvil en **Flutter** para tomar y administrar las órdenes de la taquería **Tacos Brothers**. Los meseros toman la orden en el celular y esta se envía por una **API REST** a la **computadora central** del restaurante, donde la ven cocina y caja.

> Entrega final: toma de órdenes, cocina (KDS), caja y notificaciones funcionando con datos de demostración. Índice de entregables en [`docs/ENTREGA.md`](docs/ENTREGA.md).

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
| carlos | 1111 | Cocinero |
| ana | 4321 | Cajera |
| admin | 0000 | Gerente |

El login valida contra usuarios de demostración (`lib/services/auth_service.dart`) y el estado de mesas, órdenes, cocina y caja vive en `OrdenStore` (`lib/services/orden_store.dart`), en memoria. Cada método del store equivale a un endpoint de [`docs/API.md`](docs/API.md), así que conectar el backend solo cambia su cuerpo.

## Cómo ejecutarla

Requisitos: Flutter 3.10 o superior.

```bash
git clone https://github.com/VictorBecerraB/bbv_restaurant.git
cd bbv_restaurant
flutter create .        # genera las carpetas de plataforma si faltan
flutter pub get
flutter run             # elige Windows, Chrome o un emulador Android
```

Pruebas:

```bash
flutter test
```

## Estructura

```
lib/
├── main.dart                   # rutas /login y /home; provee el OrdenStore
├── theme/app_theme.dart        # colores y tema de Tacos Brothers
├── models/                     # Usuario, Mesa, Categoria/Platillo, Orden/ItemOrden/Pago
├── data/                       # mesas y menú de demostración
├── services/
│   ├── auth_service.dart
│   ├── orden_store.dart        # reglas de negocio: mesas, órdenes, cocina, caja, avisos
│   └── store_scope.dart        # InheritedNotifier que expone el store
├── screens/                    # login, home, tomar orden, resumen, detalle, órdenes,
│                               # notificaciones, cocina, caja, cobro, corte, menú admin
├── widgets/                    # MesaCard, StatCard, CantidadStepper, EtiquetaEstado
└── utils/formato.dart
test/                           # pruebas del store y de los flujos por rol
docs/                           # API, base de datos, manual de usuario, mockups, propuesta
```

## Arquitectura (resumen)

- **App móvil:** Flutter 3 + Dart.
- **API:** Node.js + NestJS, REST + WebSockets (Socket.IO), JWT.
- **Base de datos:** PostgreSQL 16.
- **Sistema central (cocina y caja):** Flutter Desktop para Windows.

Equipo: Víctor Becerra Benavides.
