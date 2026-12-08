import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/formato.dart';
import 'menu.dart';
import 'usuario.dart';

/// Estado de cada platillo de una orden (`order_items.status`).
/// Cocina avanza pendiente → preparando → listo; el mesero lo marca entregado.
enum EstadoItem { pendiente, preparando, listo, entregado, cancelado }

extension EstadoItemUI on EstadoItem {
  String get etiqueta {
    switch (this) {
      case EstadoItem.pendiente:
        return 'Pendiente';
      case EstadoItem.preparando:
        return 'En preparación';
      case EstadoItem.listo:
        return 'Listo';
      case EstadoItem.entregado:
        return 'Entregado';
      case EstadoItem.cancelado:
        return 'Cancelado';
    }
  }

  Color get color {
    switch (this) {
      case EstadoItem.pendiente:
        return AppColors.muted;
      case EstadoItem.preparando:
        return AppColors.ocupada;
      case EstadoItem.listo:
        return AppColors.libre;
      case EstadoItem.entregado:
        return AppColors.porCobrar;
      case EstadoItem.cancelado:
        return AppColors.cancelado;
    }
  }

  /// Valor que viaja en la API (PATCH /orders/{id}/items/{itemId}/status).
  String get apiValue => const {
        EstadoItem.pendiente: 'pending',
        EstadoItem.preparando: 'preparing',
        EstadoItem.listo: 'ready',
        EstadoItem.entregado: 'delivered',
        EstadoItem.cancelado: 'cancelled',
      }[this]!;

  static EstadoItem desdeApi(String valor) =>
      EstadoItem.values.firstWhere((e) => e.apiValue == valor, orElse: () => EstadoItem.pendiente);
}

/// Estado de la orden (`orders.status`); `porCobrar` = el mesero pidió la cuenta.
enum EstadoOrden { abierta, porCobrar, pagada, cancelada }

extension EstadoOrdenUI on EstadoOrden {
  /// Valor de `orders.status` en la API.
  String get apiValue => const {
        EstadoOrden.abierta: 'open',
        EstadoOrden.porCobrar: 'billing',
        EstadoOrden.pagada: 'closed',
        EstadoOrden.cancelada: 'cancelled',
      }[this]!;

  static EstadoOrden desdeApi(String valor) =>
      EstadoOrden.values.firstWhere((e) => e.apiValue == valor, orElse: () => EstadoOrden.abierta);

  String get etiqueta {
    switch (this) {
      case EstadoOrden.abierta:
        return 'Abierta';
      case EstadoOrden.porCobrar:
        return 'Por cobrar';
      case EstadoOrden.pagada:
        return 'Pagada';
      case EstadoOrden.cancelada:
        return 'Cancelada';
    }
  }

  Color get color {
    switch (this) {
      case EstadoOrden.abierta:
        return AppColors.ocupada;
      case EstadoOrden.porCobrar:
        return AppColors.porCobrar;
      case EstadoOrden.pagada:
        return AppColors.libre;
      case EstadoOrden.cancelada:
        return AppColors.cancelado;
    }
  }
}

/// Forma de pago (`payments.method`).
enum MetodoPago { efectivo, tarjeta, transferencia }

extension MetodoPagoUI on MetodoPago {
  /// Valor de `payments.method` en la API.
  String get apiValue => const {
        MetodoPago.efectivo: 'cash',
        MetodoPago.tarjeta: 'card',
        MetodoPago.transferencia: 'transfer',
      }[this]!;

  static MetodoPago desdeApi(String valor) =>
      MetodoPago.values.firstWhere((m) => m.apiValue == valor, orElse: () => MetodoPago.efectivo);

  String get etiqueta {
    switch (this) {
      case MetodoPago.efectivo:
        return 'Efectivo';
      case MetodoPago.tarjeta:
        return 'Tarjeta';
      case MetodoPago.transferencia:
        return 'Transferencia';
    }
  }

  IconData get icono {
    switch (this) {
      case MetodoPago.efectivo:
        return Icons.payments_outlined;
      case MetodoPago.tarjeta:
        return Icons.credit_card;
      case MetodoPago.transferencia:
        return Icons.swap_horiz;
    }
  }
}

/// Lo que el mesero elige en el menú antes de enviar la orden.
class LineaPedido {
  final Platillo platillo;
  final int cantidad;
  final String notas;

  const LineaPedido({required this.platillo, required this.cantidad, this.notas = ''});

  LineaPedido copyWith({int? cantidad, String? notas}) => LineaPedido(
        platillo: platillo,
        cantidad: cantidad ?? this.cantidad,
        notas: notas ?? this.notas,
      );

  double get importe => redondear(platillo.precio * cantidad);
}

/// Cuerpo de POST /api/v1/orders (ver docs/API.md).
/// [tableId] es el id de la mesa en la base; si se omite se usa el número.
Map<String, dynamic> cuerpoCrearOrden(int mesa, int comensales, List<LineaPedido> lineas, {int? tableId}) => {
      'tableId': tableId ?? mesa,
      'guests': comensales,
      'items': cuerpoLineas(lineas),
    };

List<Map<String, dynamic>> cuerpoLineas(List<LineaPedido> lineas) => [
      for (final l in lineas) {'menuItemId': l.platillo.id, 'quantity': l.cantidad, 'notes': l.notas.trim()},
    ];

/// Platillo dentro de una orden (tabla `order_items`).
/// `precioUnitario` se copia al crear la orden: un cambio de precio del menú
/// no altera cuentas ya abiertas.
class ItemOrden {
  final int id;
  final Platillo platillo;
  final double precioUnitario;
  int cantidad;
  String notas;
  EstadoItem estado;
  String? motivoCancelacion;

  ItemOrden({
    required this.id,
    required this.platillo,
    required this.cantidad,
    this.notas = '',
    this.estado = EstadoItem.pendiente,
    this.motivoCancelacion,
    double? precioUnitario,
  }) : precioUnitario = precioUnitario ?? platillo.precio;

  bool get vigente => estado != EstadoItem.cancelado;

  double get importe => vigente ? redondear(precioUnitario * cantidad) : 0;
}

/// Pago registrado en caja (tabla `payments`). Una orden puede tener varios
/// (cuenta dividida).
class Pago {
  final int id;
  final MetodoPago metodo;
  final double monto;
  final double? recibido;
  final double? cambio;
  final int cajeroId;
  final DateTime fecha;

  factory Pago.fromJson(Map<String, dynamic> j) => Pago(
        id: j['id'] as int,
        metodo: MetodoPagoUI.desdeApi(j['method'] as String),
        monto: (j['amount'] as num).toDouble(),
        recibido: (j['received'] as num?)?.toDouble(),
        cambio: (j['change'] as num?)?.toDouble(),
        cajeroId: j['cashierId'] as int,
        fecha: DateTime.parse(j['paidAt'] as String).toLocal(),
      );

  const Pago({
    required this.id,
    required this.metodo,
    required this.monto,
    required this.cajeroId,
    required this.fecha,
    this.recibido,
    this.cambio,
  });
}

/// Orden de una mesa (tabla `orders`).
class Orden {
  final int id;
  final int mesa;
  final Usuario mesero;
  int comensales;
  final DateTime creadaEn;
  EstadoOrden estado;
  final List<ItemOrden> items;
  final List<Pago> pagos = [];
  double descuentoPct;
  double propina;
  DateTime? cerradaEn;

  Orden({
    required this.id,
    required this.mesa,
    required this.mesero,
    required this.comensales,
    required this.creadaEn,
    this.estado = EstadoOrden.abierta,
    this.descuentoPct = 0,
    this.propina = 0,
    List<ItemOrden>? items,
  }) : items = items ?? [];

  /// La mesa sigue ocupada mientras la orden esté abierta o por cobrar.
  bool get activa => estado == EstadoOrden.abierta || estado == EstadoOrden.porCobrar;

  Iterable<ItemOrden> get itemsVigentes => items.where((i) => i.vigente);

  double get subtotal => redondear(itemsVigentes.fold(0.0, (s, i) => s + i.importe));
  double get descuento => redondear(subtotal * descuentoPct / 100);
  double get total => redondear(subtotal - descuento + propina);
  double get pagado => redondear(pagos.fold(0.0, (s, p) => s + p.monto));
  double get saldo => max(0.0, redondear(total - pagado));

  /// Hay platillos que cocina todavía no termina.
  bool get enCocina =>
      itemsVigentes.any((i) => i.estado == EstadoItem.pendiente || i.estado == EstadoItem.preparando);

  /// Todo lo vigente está listo o entregado (evento `order.ready`).
  bool get lista =>
      itemsVigentes.isNotEmpty &&
      itemsVigentes.every((i) => i.estado == EstadoItem.listo || i.estado == EstadoItem.entregado);

  int get piezas => itemsVigentes.fold(0, (s, i) => s + i.cantidad);

  /// Orden tal como la regresa la API (GET /orders, GET /orders/{id}).
  /// [platillo] busca el platillo del menú por id (puede no existir si se borró).
  factory Orden.fromJson(Map<String, dynamic> j, Platillo? Function(int id) platillo) {
    final mesero = j['waiter'] as Map<String, dynamic>;
    final orden = Orden(
      id: j['id'] as int,
      mesa: j['tableNumber'] as int,
      mesero: Usuario(id: mesero['id'] as int, nombre: mesero['name'] as String, usuario: '', rol: Rol.mesero),
      comensales: j['guests'] as int,
      creadaEn: DateTime.parse(j['createdAt'] as String).toLocal(),
      estado: EstadoOrdenUI.desdeApi(j['status'] as String),
      descuentoPct: (j['discountPct'] as num).toDouble(),
      propina: (j['tip'] as num).toDouble(),
    );
    final cerrada = j['closedAt'] as String?;
    if (cerrada != null) orden.cerradaEn = DateTime.parse(cerrada).toLocal();
    for (final i in (j['items'] as List).cast<Map<String, dynamic>>()) {
      final menuId = i['menuItemId'] as int;
      final precio = (i['unitPrice'] as num).toDouble();
      orden.items.add(ItemOrden(
        id: i['id'] as int,
        platillo: platillo(menuId) ??
            Platillo(id: menuId, categoriaId: 0, nombre: i['name'] as String, descripcion: '', precio: precio),
        precioUnitario: precio,
        cantidad: i['quantity'] as int,
        notas: (i['notes'] as String?) ?? '',
        estado: EstadoItemUI.desdeApi(i['status'] as String),
        motivoCancelacion: i['cancelReason'] as String?,
      ));
    }
    orden.pagos.addAll((j['payments'] as List).cast<Map<String, dynamic>>().map(Pago.fromJson));
    return orden;
  }
}
