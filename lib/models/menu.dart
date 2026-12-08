import 'package:flutter/material.dart';

/// Categoría del menú (tabla `categories`).
class Categoria {
  final int id;
  final String nombre;
  final IconData icono;

  const Categoria({required this.id, required this.nombre, required this.icono});
}

/// Platillo del menú (tabla `menu_items`).
class Platillo {
  final int id;
  final int categoriaId;
  final String nombre;
  final String descripcion;
  final double precio;
  final bool disponible;

  const Platillo({
    required this.id,
    required this.categoriaId,
    required this.nombre,
    required this.descripcion,
    required this.precio,
    this.disponible = true,
  });

  Platillo copyWith({double? precio, bool? disponible}) => Platillo(
        id: id,
        categoriaId: categoriaId,
        nombre: nombre,
        descripcion: descripcion,
        precio: precio ?? this.precio,
        disponible: disponible ?? this.disponible,
      );

  /// Respuesta esperada de GET /api/v1/menu/items.
  factory Platillo.fromJson(Map<String, dynamic> json) => Platillo(
        id: json['id'] as int,
        categoriaId: json['categoryId'] as int,
        nombre: json['name'] as String,
        descripcion: (json['description'] as String?) ?? '',
        precio: (json['price'] as num).toDouble(),
        disponible: (json['available'] as bool?) ?? true,
      );
}
