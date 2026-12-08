import 'package:flutter/foundation.dart';

import '../data/datos_demo.dart';
import '../data/menu_demo.dart';
import '../models/menu.dart';
import '../models/mesa.dart';
import '../models/orden.dart';
import '../models/usuario.dart';
import '../utils/formato.dart';

/// Error de regla de negocio (equivale a un 409/400 de la API). El mensaje
/// está pensado para mostrarse al usuario.
class ReglaNegocioException implements Exception {
  final String mensaje;
  const ReglaNegocioException(this.mensaje);

  @override
  String toString() => mensaje;
}

/// Aviso para un usuario o un rol (eventos `order.created`, `item.status_changed`,
/// `order.ready`, ...).
class Notificacion {
  final int id;
  final String titulo;
  final String detalle;
  final DateTime fecha;
  final int? usuarioId;
  final Rol? rol;
  bool leida;

  Notificacion({
    required this.id,
    required this.titulo,
    required this.detalle,
    required this.fecha,
    this.usuarioId,
    this.rol,
    this.leida = false,
  });

  bool esPara(Usuario u) => u.rol == Rol.gerente || usuarioId == u.id || (rol != null && rol == u.rol);
}

/// Datos del corte de caja / reporte del día.
class ResumenVentas {
  final int ordenes;
  final double ventas;
  final double propinas;
  final double descuentos;
  final Map<MetodoPago, double> porMetodo;
  final Map<String, int> platillos;
  final Map<String, double> porMesero;

  const ResumenVentas({
    required this.ordenes,
    required this.ventas,
    required this.propinas,
    required this.descuentos,
    required this.porMetodo,
    required this.platillos,
    required this.porMesero,
  });
}

/// Fuente única de verdad de la app en esta entrega: mesas, menú, órdenes,
/// cocina, caja y notificaciones.
///
/// Vive en memoria. Cada método público equivale a un endpoint de la API
/// (ver docs/API.md); al conectar el backend solo cambia el cuerpo de estos
/// métodos y las pantallas siguen igual.
class OrdenStore extends ChangeNotifier {
  OrdenStore({DateTime Function()? ahora, bool sembrar = true}) : _ahora = ahora ?? DateTime.now {
    if (sembrar) _sembrarDemo();
  }

  static const Usuario _luis = Usuario(id: 3, nombre: 'Luis Hernández', usuario: 'luis', rol: Rol.mesero);
  static const Usuario _carla = Usuario(id: 5, nombre: 'Carla Méndez', usuario: 'carla', rol: Rol.mesero);

  final DateTime Function() _ahora;
  final List<Platillo> _menu = List.of(menuDemo);
  final List<Orden> _ordenes = [];
  final List<Notificacion> _notificaciones = [];
  int _sigOrden = 1001;
  int _sigItem = 1;
  int _sigPago = 1;
  int _sigNotif = 1;

  DateTime get ahora => _ahora();

  // ───────────────────────── Menú ─────────────────────────

  List<Categoria> get categorias => categoriasDemo;

  List<Platillo> get menu => List.unmodifiable(_menu);

  List<Platillo> platillosDe(int categoriaId) =>
      _menu.where((p) => p.categoriaId == categoriaId).toList();

  Platillo _platillo(int id) => _menu.firstWhere((p) => p.id == id);

  /// PATCH /menu/items/{id}: agota o vuelve a habilitar un platillo (`menu.updated`).
  void setDisponible(int platilloId, bool disponible) {
    final i = _menu.indexWhere((p) => p.id == platilloId);
    if (i < 0) throw const ReglaNegocioException('El platillo no existe');
    _menu[i] = _menu[i].copyWith(disponible: disponible);
    notifyListeners();
  }

  // ───────────────────────── Mesas ─────────────────────────

  /// Mesas con su estado calculado a partir de las órdenes (GET /tables).
  List<Mesa> get mesas => [
        for (final base in mesasDemo)
          () {
            final o = ordenActivaDeMesa(base.numero);
            if (o == null) {
              return Mesa(numero: base.numero, zona: base.zona, asientos: base.asientos, estado: EstadoMesa.libre);
            }
            return Mesa(
              numero: base.numero,
              zona: base.zona,
              asientos: base.asientos,
              estado: o.estado == EstadoOrden.porCobrar ? EstadoMesa.porCobrar : EstadoMesa.ocupada,
              comensales: o.comensales,
              minutos: ahora.difference(o.creadaEn).inMinutes,
              total: o.total,
              mesero: o.mesero.nombre.split(' ').first,
              ordenId: o.id,
            );
          }(),
      ];

  // ───────────────────────── Consultas de órdenes ─────────────────────────

  Orden? ordenPorId(int id) {
    for (final o in _ordenes) {
      if (o.id == id) return o;
    }
    return null;
  }

  Orden? ordenActivaDeMesa(int mesa) {
    for (final o in _ordenes) {
      if (o.mesa == mesa && o.activa) return o;
    }
    return null;
  }

  List<Orden> get ordenesActivas => _ordenes.where((o) => o.activa).toList();

  /// Órdenes activas del mesero (para "Mis órdenes").
  List<Orden> ordenesDeMesero(int meseroId) =>
      ordenesActivas.where((o) => o.mesero.id == meseroId).toList();

  /// Comandas que ve cocina: tienen algún platillo pendiente, en preparación
  /// o listo sin entregar. Las más antiguas van primero.
  List<Orden> get ordenesCocina {
    final lista = ordenesActivas
        .where((o) => o.itemsVigentes.any((i) =>
            i.estado == EstadoItem.pendiente ||
            i.estado == EstadoItem.preparando ||
            i.estado == EstadoItem.listo))
        .toList();
    lista.sort((a, b) => a.creadaEn.compareTo(b.creadaEn));
    return lista;
  }

  /// GET /orders?status=billing: cuentas que caja puede cobrar.
  List<Orden> get ordenesPorCobrar =>
      ordenesActivas.where((o) => o.estado == EstadoOrden.porCobrar).toList();

  /// Órdenes abiertas que todavía no piden la cuenta.
  List<Orden> get ordenesEnCurso =>
      ordenesActivas.where((o) => o.estado == EstadoOrden.abierta).toList();

  List<Orden> get ordenesPagadas =>
      _ordenes.where((o) => o.estado == EstadoOrden.pagada).toList();

  // ───────────────────────── Mesero ─────────────────────────

  /// POST /orders. Falla (409) si la mesa ya tiene una orden activa.
  Orden crearOrden({
    required int mesa,
    required int comensales,
    required Usuario mesero,
    required List<LineaPedido> lineas,
  }) {
    if (!mesasDemo.any((m) => m.numero == mesa)) {
      throw ReglaNegocioException('La mesa $mesa no existe');
    }
    if (ordenActivaDeMesa(mesa) != null) {
      throw ReglaNegocioException('La mesa $mesa ya tiene una orden abierta');
    }
    if (comensales < 1) {
      throw const ReglaNegocioException('Indica cuántos comensales son');
    }
    _validarLineas(lineas);

    final orden = Orden(
      id: _sigOrden++,
      mesa: mesa,
      mesero: mesero,
      comensales: comensales,
      creadaEn: ahora,
    );
    _agregarLineas(orden, lineas);
    _ordenes.add(orden);
    _notificar(
      'Nueva orden · Mesa $mesa',
      '${orden.piezas} platillos de ${mesero.nombre.split(' ').first}',
      rol: Rol.cocinero,
    );
    notifyListeners();
    return orden;
  }

  /// POST /orders/{id}/items: agrega platillos a una orden abierta.
  void agregarItems(int ordenId, List<LineaPedido> lineas) {
    final orden = _requerirOrden(ordenId);
    if (orden.estado != EstadoOrden.abierta) {
      throw const ReglaNegocioException('La cuenta ya se pidió; reabre la orden para agregar platillos');
    }
    _validarLineas(lineas);
    _agregarLineas(orden, lineas);
    _notificar(
      'Orden actualizada · Mesa ${orden.mesa}',
      'Se agregaron ${lineas.fold<int>(0, (s, l) => s + l.cantidad)} platillos',
      rol: Rol.cocinero,
    );
    notifyListeners();
  }

  /// DELETE /orders/{id}/items/{itemId}: cancela un platillo con motivo.
  void cancelarItem(int ordenId, int itemId, String motivo) {
    final orden = _requerirOrden(ordenId);
    final item = _requerirItem(orden, itemId);
    if (orden.estado != EstadoOrden.abierta) {
      throw const ReglaNegocioException('No se puede cancelar: la cuenta ya se pidió');
    }
    if (motivo.trim().isEmpty) {
      throw const ReglaNegocioException('Escribe el motivo de la cancelación');
    }
    if (!item.vigente) {
      throw const ReglaNegocioException('El platillo ya estaba cancelado');
    }
    if (item.estado == EstadoItem.entregado) {
      throw const ReglaNegocioException('El platillo ya se entregó; pide al gerente que lo ajuste');
    }
    item.estado = EstadoItem.cancelado;
    item.motivoCancelacion = motivo.trim();
    if (orden.itemsVigentes.isEmpty) {
      orden.estado = EstadoOrden.cancelada;
      orden.cerradaEn = ahora;
    }
    notifyListeners();
  }

  /// Marca como entregados todos los platillos listos de la orden.
  void entregarListos(int ordenId) {
    final orden = _requerirOrden(ordenId);
    var cambios = 0;
    for (final i in orden.items) {
      if (i.estado == EstadoItem.listo) {
        i.estado = EstadoItem.entregado;
        cambios++;
      }
    }
    if (cambios == 0) {
      throw const ReglaNegocioException('No hay platillos listos por entregar');
    }
    notifyListeners();
  }

  /// El mesero pide la cuenta: la mesa pasa a "por cobrar" y avisa a caja.
  void pedirCuenta(int ordenId) {
    final orden = _requerirOrden(ordenId);
    if (orden.estado != EstadoOrden.abierta) {
      throw const ReglaNegocioException('La cuenta ya fue solicitada');
    }
    if (orden.enCocina) {
      throw const ReglaNegocioException('Aún hay platillos en cocina');
    }
    if (orden.itemsVigentes.any((i) => i.estado == EstadoItem.listo)) {
      throw const ReglaNegocioException('Marca como entregados los platillos listos antes de pedir la cuenta');
    }
    orden.estado = EstadoOrden.porCobrar;
    _notificar(
      'Cuenta solicitada · Mesa ${orden.mesa}',
      'Total ${pesos(orden.total)}',
      rol: Rol.cajero,
    );
    notifyListeners();
  }

  /// Regresa la mesa a "ocupada" si aún no se registra ningún pago.
  void reabrirOrden(int ordenId) {
    final orden = _requerirOrden(ordenId);
    if (orden.estado != EstadoOrden.porCobrar) {
      throw const ReglaNegocioException('La orden no está por cobrar');
    }
    if (orden.pagos.isNotEmpty) {
      throw const ReglaNegocioException('Ya hay pagos registrados; termina de cobrar la cuenta');
    }
    orden.estado = EstadoOrden.abierta;
    orden.descuentoPct = 0;
    orden.propina = 0;
    notifyListeners();
  }

  // ───────────────────────── Cocina ─────────────────────────

  static const Map<EstadoItem, EstadoItem> _siguienteEstado = {
    EstadoItem.pendiente: EstadoItem.preparando,
    EstadoItem.preparando: EstadoItem.listo,
    EstadoItem.listo: EstadoItem.entregado,
  };

  /// PATCH /orders/{id}/items/{itemId}/status
  /// pendiente → preparando → listo → entregado.
  void cambiarEstadoItem(int ordenId, int itemId, EstadoItem nuevo) {
    final orden = _requerirOrden(ordenId);
    final item = _requerirItem(orden, itemId);
    if (_siguienteEstado[item.estado] != nuevo) {
      throw ReglaNegocioException(
          'No se puede pasar de "${item.estado.etiqueta}" a "${nuevo.etiqueta}"');
    }
    item.estado = nuevo;

    if (nuevo == EstadoItem.listo) {
      _notificar(
        'Mesa ${orden.mesa} · platillo listo',
        '${item.platillo.nombre} ×${item.cantidad}',
        usuarioId: orden.mesero.id,
      );
      if (orden.lista && orden.itemsVigentes.length > 1) {
        _notificar(
          'Mesa ${orden.mesa} · orden completa',
          'Todo está listo para servir',
          usuarioId: orden.mesero.id,
        );
      }
    }
    notifyListeners();
  }

  /// Cocina marca de una vez todos los platillos pendientes como "en preparación".
  void iniciarPreparacion(int ordenId) {
    final orden = _requerirOrden(ordenId);
    for (final i in orden.items) {
      if (i.estado == EstadoItem.pendiente) i.estado = EstadoItem.preparando;
    }
    notifyListeners();
  }

  // ───────────────────────── Caja ─────────────────────────

  /// Define descuento (%) y propina ($) antes del primer pago.
  void aplicarAjustes(int ordenId, {required double descuentoPct, required double propina}) {
    final orden = _requerirOrden(ordenId);
    if (orden.estado != EstadoOrden.porCobrar) {
      throw const ReglaNegocioException('Solo se puede ajustar una cuenta por cobrar');
    }
    if (orden.pagos.isNotEmpty) {
      throw const ReglaNegocioException('Ya hay pagos registrados; no se puede cambiar el descuento ni la propina');
    }
    if (descuentoPct < 0 || descuentoPct > 100) {
      throw const ReglaNegocioException('El descuento debe estar entre 0 y 100%');
    }
    if (propina < 0) {
      throw const ReglaNegocioException('La propina no puede ser negativa');
    }
    orden.descuentoPct = descuentoPct;
    orden.propina = redondear(propina);
    notifyListeners();
  }

  /// POST /orders/{id}/payments. Cuando el saldo llega a cero la orden se
  /// cierra y la mesa queda libre.
  Pago registrarPago(
    int ordenId, {
    required MetodoPago metodo,
    required double monto,
    required int cajeroId,
    double? recibido,
  }) {
    final orden = _requerirOrden(ordenId);
    if (orden.estado != EstadoOrden.porCobrar) {
      throw const ReglaNegocioException('La cuenta no está lista para cobrarse');
    }
    final montoR = redondear(monto);
    if (montoR <= 0) {
      throw const ReglaNegocioException('El monto debe ser mayor a cero');
    }
    if (montoR > orden.saldo + 0.005) {
      throw ReglaNegocioException('El monto excede el saldo (${pesos(orden.saldo)})');
    }
    double? cambio;
    if (metodo == MetodoPago.efectivo) {
      if (recibido == null || recibido + 0.005 < montoR) {
        throw const ReglaNegocioException('El efectivo recibido no cubre el monto');
      }
      cambio = redondear(recibido - montoR);
    }
    final pago = Pago(
      id: _sigPago++,
      metodo: metodo,
      monto: montoR,
      recibido: metodo == MetodoPago.efectivo ? recibido : null,
      cambio: cambio,
      cajeroId: cajeroId,
      fecha: ahora,
    );
    orden.pagos.add(pago);
    if (orden.saldo <= 0.005) {
      orden.estado = EstadoOrden.pagada;
      orden.cerradaEn = ahora;
    }
    notifyListeners();
    return pago;
  }

  /// Corte de caja / reporte de ventas del día (GET /reports/sales).
  ResumenVentas resumenDelDia() {
    final pagadas = ordenesPagadas;
    final porMetodo = <MetodoPago, double>{for (final m in MetodoPago.values) m: 0};
    final platillos = <String, int>{};
    final porMesero = <String, double>{};
    var ventas = 0.0, propinas = 0.0, descuentos = 0.0;

    for (final o in pagadas) {
      ventas += o.total;
      propinas += o.propina;
      descuentos += o.descuento;
      porMesero.update(o.mesero.nombre, (v) => v + o.total, ifAbsent: () => o.total);
      for (final i in o.itemsVigentes) {
        platillos.update(i.platillo.nombre, (v) => v + i.cantidad, ifAbsent: () => i.cantidad);
      }
      for (final p in o.pagos) {
        porMetodo[p.metodo] = porMetodo[p.metodo]! + p.monto;
      }
    }
    return ResumenVentas(
      ordenes: pagadas.length,
      ventas: redondear(ventas),
      propinas: redondear(propinas),
      descuentos: redondear(descuentos),
      porMetodo: porMetodo,
      platillos: platillos,
      porMesero: porMesero,
    );
  }

  // ───────────────────────── Notificaciones ─────────────────────────

  List<Notificacion> notificacionesPara(Usuario u) {
    final lista = _notificaciones.where((n) => n.esPara(u)).toList();
    lista.sort((a, b) => b.fecha.compareTo(a.fecha));
    return lista;
  }

  int noLeidas(Usuario u) => _notificaciones.where((n) => n.esPara(u) && !n.leida).length;

  void marcarLeidas(Usuario u) {
    var cambio = false;
    for (final n in _notificaciones) {
      if (n.esPara(u) && !n.leida) {
        n.leida = true;
        cambio = true;
      }
    }
    if (cambio) notifyListeners();
  }

  void _notificar(String titulo, String detalle, {int? usuarioId, Rol? rol}) {
    _notificaciones.add(Notificacion(
      id: _sigNotif++,
      titulo: titulo,
      detalle: detalle,
      fecha: ahora,
      usuarioId: usuarioId,
      rol: rol,
    ));
  }

  // ───────────────────────── Internos ─────────────────────────

  Orden _requerirOrden(int id) {
    final o = ordenPorId(id);
    if (o == null) throw const ReglaNegocioException('La orden no existe');
    if (!o.activa) throw const ReglaNegocioException('La orden ya está cerrada');
    return o;
  }

  ItemOrden _requerirItem(Orden orden, int itemId) {
    for (final i in orden.items) {
      if (i.id == itemId) return i;
    }
    throw const ReglaNegocioException('El platillo no existe en la orden');
  }

  void _validarLineas(List<LineaPedido> lineas) {
    if (lineas.isEmpty) {
      throw const ReglaNegocioException('Agrega al menos un platillo');
    }
    for (final l in lineas) {
      if (l.cantidad < 1) {
        throw const ReglaNegocioException('La cantidad debe ser al menos 1');
      }
      if (!_platillo(l.platillo.id).disponible) {
        throw ReglaNegocioException('${l.platillo.nombre} ya no está disponible');
      }
    }
  }

  void _agregarLineas(Orden orden, List<LineaPedido> lineas) {
    for (final l in lineas) {
      // Se toma el precio vigente del menú y se copia al ítem.
      orden.items.add(ItemOrden(
        id: _sigItem++,
        platillo: _platillo(l.platillo.id),
        cantidad: l.cantidad,
        notas: l.notas.trim(),
      ));
    }
  }

  // ───────────────────────── Datos de demostración ─────────────────────────

  void _sembrarDemo() {
    void orden(int mesa, Usuario mesero, int comensales, int minutos, EstadoOrden estado,
        List<(int, int, EstadoItem, String)> items) {
      final o = Orden(
        id: _sigOrden++,
        mesa: mesa,
        mesero: mesero,
        comensales: comensales,
        creadaEn: ahora.subtract(Duration(minutes: minutos)),
        estado: estado,
      );
      for (final (platilloId, cantidad, estadoItem, notas) in items) {
        o.items.add(ItemOrden(
          id: _sigItem++,
          platillo: _platillo(platilloId),
          cantidad: cantidad,
          notas: notas,
          estado: estadoItem,
        ));
      }
      _ordenes.add(o);
    }

    orden(2, _luis, 3, 12, EstadoOrden.abierta, [
      (12, 3, EstadoItem.preparando, 'sin piña'),
      (41, 2, EstadoItem.listo, ''),
    ]);
    orden(4, _luis, 5, 48, EstadoOrden.porCobrar, [
      (12, 6, EstadoItem.entregado, ''),
      (20, 2, EstadoItem.entregado, ''),
      (40, 5, EstadoItem.entregado, ''),
    ]);
    orden(5, _luis, 2, 25, EstadoOrden.abierta, [
      (14, 2, EstadoItem.entregado, ''),
      (42, 2, EstadoItem.entregado, ''),
    ]);
    orden(7, _carla, 4, 8, EstadoOrden.abierta, [
      (13, 4, EstadoItem.pendiente, 'bien dorado'),
      (43, 2, EstadoItem.pendiente, ''),
    ]);
    orden(9, _carla, 6, 55, EstadoOrden.porCobrar, [
      (16, 6, EstadoItem.entregado, ''),
      (50, 2, EstadoItem.entregado, ''),
      (43, 6, EstadoItem.entregado, ''),
    ]);
    orden(10, _luis, 1, 5, EstadoOrden.abierta, [
      (15, 2, EstadoItem.pendiente, ''),
    ]);

    _notificar('Mesa 2 · platillo listo', 'Agua de jamaica ×2', usuarioId: _luis.id);
    _notificar('Cuenta solicitada · Mesa 4', 'Total ${pesos(_ordenes[1].total)}', rol: Rol.cajero);
    _notificar('Cuenta solicitada · Mesa 9', 'Total ${pesos(_ordenes[4].total)}', rol: Rol.cajero);
  }
}
