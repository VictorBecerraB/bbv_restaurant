# Manual de usuario · BBV Restaurant

Sistema de comandas de **Tacos Brothers**. Los meseros toman la orden en el celular, cocina la ve al instante y caja cobra la cuenta.

## 1. Antes de empezar

### Usuarios de prueba

| Usuario | PIN | Rol | Qué ve |
| --- | --- | --- | --- |
| `luis` | `1234` | Mesero | Mesas, Órdenes, Perfil |
| `carla` | `2222` | Mesera | Mesas, Órdenes, Perfil |
| `carlos` | `1111` | Cocinero | Cocina, Perfil |
| `ana` | `4321` | Cajera | Caja, Mesas, Perfil |
| `admin` | `0000` | Gerente | Todo, y disponibilidad del menú |

### Cómo ejecutarla (Mac)

Primero enciende el servidor en una terminal y déjala abierta:

```bash
cd bbv_restaurant/backend
npm install      # solo la primera vez
npm start
```

Después, en otra terminal:

```bash
cd bbv_restaurant
flutter pub get
flutter run -d chrome
```

Para probar varios roles a la vez, abre la app en dos ventanas de Chrome (por ejemplo, mesero en una y cocina en otra): los cambios aparecen en la otra en unos 3 segundos. Sin servidor puedes usar `flutter run -d chrome --dart-define=DEMO=true`.

### Colores de las mesas

| Color | Estado | Significado |
| --- | --- | --- |
| Verde | Libre | Se puede abrir una orden |
| Naranja | Ocupada | Tiene una orden abierta |
| Azul | Por cobrar | El mesero ya pidió la cuenta |

## 2. Iniciar y cerrar sesión

![Inicio de sesión](mockups/01_login.png)

1. Escribe tu **usuario** y tu **PIN** (4 a 6 dígitos).
2. Toca **Iniciar sesión**. Si algo está mal verás "Usuario o PIN incorrectos".
3. Para salir, toca el ícono de salida (arriba a la derecha) o entra a **Perfil → Cerrar sesión**, y confirma.

## 3. Mesero

### 3.1 Ver las mesas

![Mapa de mesas](mockups/02_inicio_mesas.png)

La pantalla **Mesas** muestra cuántas están libres, ocupadas y por cobrar. Usa los filtros **Salón, Terraza, Barra** para ver una zona. Toca una mesa para ver su detalle (comensales, tiempo, mesero y cuenta).

### 3.2 Tomar una orden

![Tomar orden](mockups/03_tomar_orden_menu.png)

1. Toca una mesa **libre** y luego **Abrir mesa y tomar orden**, o usa el botón **Nueva orden** y elige la mesa.
2. Elige la categoría (**Tacos, Quesadillas, Bebidas, Extras**) o escribe en **Buscar platillo**.
3. Usa **+** y **−** para la cantidad. Los platillos **Agotados** no se pueden pedir.
4. Con el platillo ya agregado, toca **Agregar nota** para escribir indicaciones ("sin cebolla", "bien dorado").
5. Toca **Ver resumen**.

### 3.3 Enviar a cocina

![Resumen](mockups/04_resumen_orden.png)

1. Revisa los platillos, sus notas y el subtotal. Puedes cambiar cantidades; con 0 el platillo se quita.
2. Indica cuántos **comensales** son.
3. Toca **Enviar a cocina**. La orden aparece de inmediato en la pantalla de cocina y la mesa pasa a ocupada.

### 3.4 Agregar platillos a una orden abierta

Abre la mesa ocupada → **Ver orden** → **Agregar platillos**. Elige lo nuevo y toca **Agregar a la orden**.

### 3.5 Seguir la orden, entregar y cancelar

En la pestaña **Órdenes** ves tus órdenes activas y cuántos platillos van listos. Al tocar una, cada platillo muestra su estado: *Pendiente → En preparación → Listo → Entregado*.

- **Entregar:** cuando un platillo está *Listo*, llévalo a la mesa y toca **Entregar** (o **Entregar todo lo listo**).
- **Cancelar un platillo:** toca **Cancelar**, escribe el motivo y confirma. No se puede cancelar un platillo ya entregado ni después de pedir la cuenta.

### 3.6 Avisos

La campana de la parte superior muestra cuántos avisos nuevos tienes (por ejemplo "Mesa 2 · platillo listo"). Tócala para verlos y usa **Marcar leídas**.

### 3.7 Pedir la cuenta

1. Entrega todo lo que esté listo. La cuenta solo se puede pedir cuando cocina terminó y todo está entregado.
2. En el detalle de la orden toca **Pedir la cuenta**. La mesa se pone azul y caja recibe el aviso.
3. Si te equivocaste y todavía no se cobra nada, toca **Reabrir orden**.

## 4. Cocinero (pantalla de cocina)

![Cocina](mockups/05_cocina_kds.png)

- Cada tarjeta es una comanda, ordenada de la más antigua a la más nueva.
- El color del borde indica la espera: **verde** menos de 10 min, **amarillo** de 10 a 15 min, **rojo** más de 15 min.
- Las notas del cliente aparecen resaltadas con ⚠.
- Toca **Preparar** cuando empieces un platillo y **Listo** cuando termine. **Preparar toda la comanda** los inicia todos. Al marcar *Listo*, el mesero recibe un aviso.
- Los contadores de arriba muestran cuántos platillos están pendientes, en preparación y listos.

## 5. Cajero

![Caja](mockups/06_caja_cobro.png)

### 5.1 Cobrar una cuenta

1. En **Caja → Por cobrar**, toca la cuenta que pidió el mesero.
2. **Descuento:** elige 0, 5, 10, 15 o 20 %.
3. **Propina:** elige 0, 10, 15 o 20 %, o **Otra** para escribir un monto.
4. **Dividir cuenta:** si pagan varias personas, indica cuántas. Cada cobro es una parte y la última cubre el resto.
5. Elige la **forma de pago**: Efectivo, Tarjeta o Transferencia.
6. En efectivo escribe lo recibido (o toca **Exacto**). La app muestra el **cambio**.
7. Toca **Cobrar**. Al saldar la cuenta aparece el **ticket** (puedes tocar **Imprimir**) y la mesa queda libre.

> El descuento y la propina se fijan antes del primer pago y ya no se pueden cambiar después.

### 5.2 Corte de caja

En **Caja** toca **Corte de caja** para ver las ventas del día, propinas, descuentos, total por forma de pago, ventas por mesero y los platillos más vendidos.

## 6. Gerente

El gerente ve todas las pestañas (Mesas, Órdenes, Cocina, Caja y Perfil) y puede hacer lo que hacen los demás roles. Además, en **Perfil → Disponibilidad del menú** puede **agotar** o volver a habilitar un platillo con el interruptor. Los meseros ya no podrán pedir un platillo agotado.

## 7. Problemas frecuentes

| Mensaje | Qué hacer |
| --- | --- |
| "Usuario o PIN incorrectos" | Revisa los datos de la tabla de usuarios de prueba |
| "No se pudo conectar con el servidor" o barra roja "Sin conexión" | Revisa que `npm start` siga corriendo en `backend/`; la app se reconecta sola |
| "La mesa N ya tiene una orden abierta" | Abre la orden existente y usa **Agregar platillos** |
| "Aún hay platillos en cocina" | Espera a que cocina marque *Listo* |
| "Marca como entregados los platillos listos antes de pedir la cuenta" | Usa **Entregar todo lo listo** |
| "El efectivo recibido no cubre el monto" | Escribe una cantidad mayor o igual al monto a cobrar |
| "X ya no está disponible" | El gerente lo agotó; quítalo de la orden |

## 8. Alcance de esta versión

Los datos se guardan en la base del servidor (`backend/bbv.db`), así que no se pierden al cerrar la app. Para empezar de cero, detén el servidor y borra ese archivo. Los avisos de la campana se guardan solo en cada dispositivo. La base PostgreSQL, el tiempo real por WebSockets y la impresión en térmica están diseñados en [`API.md`](API.md) y [`BASE_DE_DATOS.md`](BASE_DE_DATOS.md) para la siguiente fase.
