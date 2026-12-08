# Entrega final · BBV Restaurant (Tacos Brothers)

Índice de los entregables solicitados.

| Entregable | Dónde está |
| --- | --- |
| **Documentación del proyecto**: problemática, mercado objetivo, solución, arquitectura y stack | [`Propuesta_BBV_Restaurant.pdf`](Propuesta_BBV_Restaurant.pdf), secciones 1 a 9 |
| **Especificación técnica**: API | [`API.md`](API.md) |
| **Especificación técnica**: base de datos | [`BASE_DE_DATOS.md`](BASE_DE_DATOS.md) |
| **Especificación técnica**: app móvil Flutter | Este repositorio (`lib/`) y la estructura descrita en el [README](../README.md) |
| **Diseño** | Mockups en [`mockups/`](mockups) |
| **Repositorios** | Monorepo: https://github.com/VictorBecerraB/bbv_restaurant. La app Flutter está en la raíz (`lib/`) y el backend en [`backend/`](../backend) |
| **Manual de usuario** | [`MANUAL_DE_USUARIO.md`](MANUAL_DE_USUARIO.md) y [`Manual_de_usuario_BBV_Restaurant.pdf`](Manual_de_usuario_BBV_Restaurant.pdf) |

## Qué incluye la app en esta entrega

| Pantalla | Rol | Estado |
| --- | --- | --- |
| Inicio de sesión | Todos | Hecha |
| Mapa de mesas y detalle | Mesero, Cajero, Gerente | Hecha |
| Tomar orden (menú, notas, búsqueda) | Mesero, Gerente | Hecha |
| Resumen y envío a cocina / agregar a orden abierta | Mesero, Gerente | Hecha |
| Detalle de orden: entregar, cancelar con motivo, pedir cuenta | Mesero, Gerente | Hecha |
| Mis órdenes y notificaciones | Mesero, Gerente | Hecha |
| Cocina (KDS) con semáforo | Cocinero, Gerente | Hecha |
| Caja: cobro, propina, descuento, dividir cuenta, ticket, corte | Cajero, Gerente | Hecha |
| Disponibilidad del menú | Gerente | Hecha |

## Pendiente (fuera del alcance de esta entrega)

- Backend: implementado en `backend/` con Node.js + Express + SQLite, y la app conectada a él. La versión de producción con NestJS + PostgreSQL está diseñada en `API.md` y `BASE_DE_DATOS.md`; las rutas y reglas son las mismas.
- Tiempo real: la app consulta la API cada 3 segundos en lugar de usar WebSockets.
- WebSockets, modo sin conexión (SQLite/drift) e impresión térmica ESC/POS: el ticket se imprime de forma simulada.
- La cocina y la caja se ejecutan dentro de la misma app Flutter según el rol; la propuesta contempla un cliente de escritorio aparte.

## Pruebas

```bash
flutter analyze
flutter test
```
