import 'package:flutter/material.dart';

import '../models/menu.dart';

/// Menú de demostración. En producción se obtiene de
/// GET /api/v1/menu/categories y GET /api/v1/menu/items.
const List<Categoria> categoriasDemo = [
  Categoria(id: 1, nombre: 'Tacos', icono: Icons.restaurant_menu),
  Categoria(id: 2, nombre: 'Quesadillas', icono: Icons.lunch_dining),
  Categoria(id: 3, nombre: 'Bebidas', icono: Icons.local_drink),
  Categoria(id: 4, nombre: 'Extras', icono: Icons.add_circle_outline),
];

const List<Platillo> menuDemo = [
  Platillo(id: 12, categoriaId: 1, nombre: 'Taco al pastor', descripcion: 'Con piña, cebolla y cilantro', precio: 22),
  Platillo(id: 13, categoriaId: 1, nombre: 'Taco de cochinita', descripcion: 'Cebolla morada encurtida', precio: 24),
  Platillo(id: 14, categoriaId: 1, nombre: 'Taco de bistec', descripcion: 'Con cebolla y cilantro', precio: 26),
  Platillo(id: 15, categoriaId: 1, nombre: 'Taco de suadero', descripcion: 'Bien dorado', precio: 24),
  Platillo(id: 16, categoriaId: 1, nombre: 'Taco de campechano', descripcion: 'Bistec con chorizo', precio: 28),
  Platillo(id: 20, categoriaId: 2, nombre: 'Quesadilla de queso', descripcion: 'Tortilla de harina, queso Oaxaca', precio: 45),
  Platillo(id: 21, categoriaId: 2, nombre: 'Quesadilla de pastor', descripcion: 'Con queso y carne al pastor', precio: 62),
  Platillo(id: 22, categoriaId: 2, nombre: 'Quesadilla de champiñón', descripcion: 'Con queso y epazote', precio: 55),
  Platillo(id: 40, categoriaId: 3, nombre: 'Agua de horchata', descripcion: 'Vaso grande', precio: 35),
  Platillo(id: 41, categoriaId: 3, nombre: 'Agua de jamaica', descripcion: 'Vaso grande', precio: 35),
  Platillo(id: 42, categoriaId: 3, nombre: 'Refresco', descripcion: 'Botella 355 ml', precio: 30),
  Platillo(id: 43, categoriaId: 3, nombre: 'Cerveza', descripcion: 'Botella 355 ml', precio: 45),
  Platillo(id: 50, categoriaId: 4, nombre: 'Guacamole', descripcion: 'Porción para compartir', precio: 55),
  Platillo(id: 51, categoriaId: 4, nombre: 'Orden de frijoles', descripcion: 'Charros', precio: 30),
  Platillo(id: 52, categoriaId: 4, nombre: 'Cebollitas asadas', descripcion: 'Orden de 4', precio: 28),
  Platillo(id: 53, categoriaId: 4, nombre: 'Queso fundido', descripcion: 'Con chorizo', precio: 70),
];
