import 'dart:async';

import 'package:flutter/material.dart';

import '../data/datos_demo.dart';
import '../data/menu_demo.dart';
import '../models/menu.dart';
import '../models/mesa.dart';
import '../models/orden.dart';
import '../models/usuario.dart';
import '../utils/formato.dart';
import 'api_client.dart';
import 'auth_service.dart';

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

/// Fuente única de verdad de la app: sesión, mesas, menú, órdenes, cocina,
/// caja y notificaciones.
///
/// Funciona en dos modos:
/// * **API** (con [api]): cada acción llama al backend (ver docs/API.md) y el
///   estado se vuelve a consultar cada [intervalo] mientras haya sesión. Los
///   avisos se generan comparando cada consulta con la anterior.
/// * **Demo** (sin [api]): todo vive en memoria con las mismas reglas que el
///   backend. Lo usan las pruebas y sirve para enseñar la app sin servidor.
///
/// Las pantallas no distinguen el modo: todas las acciones son `Future` y
/// los errores llegan como [ReglaNegocioException].
class OrdenStore extends ChangeNotifier {
  OrdenStore({
    DateTime Function()? ahora,
    bool sembrar = true,
    this.api,
    this.intervalo = const Duration(seconds: 3),
  })  : _ahora = ahora ?? DateTime.now,
        _auth = AuthService(api: api) {
    if (sembrar && api == null) _sembrarDemo();
  }

  /// Cliente del backend; `null` en modo demo.
  final ApiClient? api;

  /// Cada cuánto se consulta la API (en lugar de WebSockets).
  final Duration intervalo;

  bool get remoto => api != null;

  static const Usuario _luis = Usuario(id: 3, nombre: 'Luis Hernández', usuario: 'luis', rol: Rol.mesero);
  static const Usuario _carla = Usuario(id: 5, nombre: 'Carla Méndez', usuario: 'carla', rol: Rol.mesero);

  final DateTime Function() _ahora;
  final AuthService _auth;
  List<Categoria> _categorias = categoriasDemo;
  List<Mesa> _mesasBase = mesasDemo;
  final Map<int, int> _tablaIdPorNumero = {};
  final List<Platillo> _menu = List.of(menuDemo);
  final List<Orden> _ordenes = [];
  final List<Notificacion> _notificaciones = [];
  int _sigOrden = 1001;
  int _sigItem = 1;
  int _sigPago = 1;
  int _sigNotif = 1;

  Usuario? _usuario;
  Timer? _sondeo;
  bool _consultando = false;
  bool _primeraCarga = true;
  int _cambiosLocales = 0;
  ResumenVentas? _resumenRemoto;
  String? _errorConexion;

  DateTime get ahora => _ahora();

  /// Usuario con sesión iniciada.
  Usuario? get usuario => _usuario;

  /// Mensaje si la última consulta a la API falló (null si todo va bien).
  String? get errorConexion => _errorConexion;

  // ───────────────────────── Sesión ─────────────────────────

  /// POST /auth/login. En modo API carga el estado y empieza a consultarlo.
  Future<Usuario> iniciarSesion(String usuario, String pin) async {
    final u = await _auth.login(usuario, pin);
    _usuario = u;
    if (remoto) {
      try {
        await refrescar(lanzarError: true);
      } on ReglaNegocioException catch (e) {
        cerrarSesion();
        throw AuthException(e.mensaje);
      }
      _sondeo?.cancel();
      _sondeo = Timer.periodic(intervalo, (_) => refrescar());
    }
    notifyListeners();
    return u;
  }

  void cerrarSesion() {
    _sondeo?.cancel();
    _sondeo = null;
    _auth.logout();
    _usuario = null;
    _errorConexion = null;
  }

  @override
  void dispose() {
    _sondeo?.cancel();
    super.dispose();
  }

  // ───────────────────────── Menú ─────────────────────────

  List<Categoria> get categorias => _categorias;

  List<Platillo> get menu => List.unmodifiable(_menu);

  List<Platillo> platillosDe(int categoriaId) =>
      _menu.where((p) => p.categoriaId == categoriaId).toList();

  Platillo _platillo(int id) => _menu.firstWhere((p) => p.id == id);

  Platillo? _platilloONull(int id) {
    for (final p in _menu) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// PATCH /menu/items/{id}: agota o vuelve a habilitar un platillo (`menu.updated`).
  Future<void> setDisponible(int platilloId, bool disponible) async {
    final i = _menu.indexWhere((p) => p.id == platilloId);
    if (i < 0) throw const ReglaNegocioException('El platillo no existe');
    if (remoto) {
      final json = await _llamar((a) => a.patch('/menu/items/$platilloId', {'available': disponible}));
      _menu[i] = Platillo.fromJson(json as Map<String, dynamic>);
      notifyListeners();
      return;
    }
    _menu[i] = _menu[i].copyWith(disponible: disponible);
    notifyListeners();
  }

  // ───────────────────────── Mesas ─────────────────────────

  /// Mesas con su estado calculado a partir de las órdenes (GET /tables).
  List<Mesa> get mesas => [
        for (final base in _mesasBase)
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

  /// Zonas del restaurante en el orden en que aparecen las mesas.
  List<String> get zonas => {for (final m in _mesasBase) m.zona}.toList();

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
  Future<Orden> crearOrden({
    required int mesa,
    required int comensales,
    required Usuario mesero,
    required List<LineaPedido> lineas,
  }) async {
    if (remoto) {
      if (lineas.isEmpty) throw const ReglaNegocioException('Agrega al menos un platillo');
      final json = await _llamar((a) => a.post(
            '/orders',
            cuerpoCrearOrden(mesa, comensales, lineas, tableId: _tablaIdPorNumero[mesa]),
          ));
      return _recibirOrden(json);
    }
    if (!_mesasBase.any((m) => m.numero == mesa)) {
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
  Future<void> agregarItems(int ordenId, List<LineaPedido> lineas) async {
    if (remoto) {
      if (lineas.isEmpty) throw const ReglaNegocioException('Agrega al menos un platillo');
      _recibirOrden(await _llamar((a) => a.post('/orders/$ordenId/items', {'items': cuerpoLineas(lineas)})));
      return;
    }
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
  Future<void> cancelarItem(int ordenId, int itemId, String motivo) async {
    if (remoto) {
      if (motivo.trim().isEmpty) throw const ReglaNegocioException('Escribe el motivo de la cancelación');
      _recibirOrden(await _llamar((a) => a.delete('/orders/$ordenId/items/$itemId', {'reason': motivo.trim()})));
      return;
    }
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
  Future<void> entregarListos(int ordenId) async {
    final orden = _requerirOrden(ordenId);
    if (remoto) {
      final listos = orden.items.where((i) => i.estado == EstadoItem.listo).toList();
      if (listos.isEmpty) throw const ReglaNegocioException('No hay platillos listos por entregar');
      for (final i in listos) {
        _recibirOrden(await _llamar((a) => a.patch(
              '/orders/$ordenId/items/${i.id}/status',
              {'status': EstadoItem.entregado.apiValue},
            )));
      }
      return;
    }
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
  Future<void> pedirCuenta(int ordenId) async {
    if (remoto) {
      _recibirOrden(await _llamar((a) => a.post('/orders/$ordenId/billing')));
      return;
    }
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
  Future<void> reabrirOrden(int ordenId) async {
    if (remoto) {
      _recibirOrden(await _llamar((a) => a.post('/orders/$ordenId/reopen')));
      return;
    }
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
  Future<void> cambiarEstadoItem(int ordenId, int itemId, EstadoItem nuevo) async {
    if (remoto) {
      _recibirOrden(await _llamar(
          (a) => a.patch('/orders/$ordenId/items/$itemId/status', {'status': nuevo.apiValue})));
      return;
    }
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
  Future<void> iniciarPreparacion(int ordenId) async {
    final orden = _requerirOrden(ordenId);
    if (remoto) {
      final pendientes = orden.items.where((i) => i.estado == EstadoItem.pendiente).toList();
      for (final i in pendientes) {
        _recibirOrden(await _llamar((a) => a.patch(
              '/orders/$ordenId/items/${i.id}/status',
              {'status': EstadoItem.preparando.apiValue},
            )));
      }
      return;
    }
    for (final i in orden.items) {
      if (i.estado == EstadoItem.pendiente) i.estado = EstadoItem.preparando;
    }
    notifyListeners();
  }

  // ───────────────────────── Caja ─────────────────────────

  /// Define descuento (%) y propina ($) antes del primer pago.
  Future<void> aplicarAjustes(int ordenId, {required double descuentoPct, required double propina}) async {
    if (remoto) {
      _recibirOrden(await _llamar(
          (a) => a.patch('/orders/$ordenId', {'discountPct': descuentoPct, 'tip': redondear(propina)})));
      return;
    }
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
  Future<Pago> registrarPago(
    int ordenId, {
    required MetodoPago metodo,
    required double monto,
    required int cajeroId,
    double? recibido,
  }) async {
    if (remoto) {
      final r = await _llamar((a) => a.post('/orders/$ordenId/payments', {
            'method': metodo.apiValue,
            'amount': redondear(monto),
            if (metodo == MetodoPago.efectivo && recibido != null) 'received': recibido,
          })) as Map<String, dynamic>;
      final orden = _recibirOrden(r['order']);
      final pagoId = r['paymentId'] as int;
      unawaited(_actualizarResumen());
      return orden.pagos.firstWhere((p) => p.id == pagoId);
    }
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
  /// En modo API regresa la última respuesta del servidor.
  ResumenVentas resumenDelDia() {
    if (remoto) {
      return _resumenRemoto ??
          ResumenVentas(
            ordenes: 0,
            ventas: 0,
            propinas: 0,
            descuentos: 0,
            porMetodo: {for (final m in MetodoPago.values) m: 0.0},
            platillos: const {},
            porMesero: const {},
          );
    }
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

  // ───────────────────────── Sincronización con la API ─────────────────────────

  /// Consulta menú, mesas y órdenes activas (y el reporte, para caja y
  /// gerente). Con [lanzarError] los errores llegan al que llama; si no, se
  /// guardan en [errorConexion] y se reintenta en la siguiente vuelta.
  Future<void> refrescar({bool lanzarError = false}) async {
    final a = api;
    if (a == null || _consultando) return;
    _consultando = true;
    final cambiosAntes = _cambiosLocales;
    try {
      final r = await Future.wait([
        a.get('/menu/categories'),
        a.get('/menu/items'),
        a.get('/tables'),
        a.get('/orders?status=active'),
      ]);
      final resumen = _puedeVerVentas ? await a.get('/reports/sales') : null;

      _categorias = [
        for (final c in (r[0] as List).cast<Map<String, dynamic>>())
          Categoria(id: c['id'] as int, nombre: c['name'] as String, icono: _iconoCategoria(c['id'] as int)),
      ];
      _menu
        ..clear()
        ..addAll((r[1] as List).cast<Map<String, dynamic>>().map(Platillo.fromJson));
      _tablaIdPorNumero.clear();
      _mesasBase = [
        for (final t in (r[2] as List).cast<Map<String, dynamic>>())
          () {
            _tablaIdPorNumero[t['number'] as int] = t['id'] as int;
            return Mesa(
              numero: t['number'] as int,
              zona: t['zone'] as String,
              asientos: t['seats'] as int,
              estado: EstadoMesa.libre,
            );
          }(),
      ];
      if (resumen != null) _resumenRemoto = _resumenDesdeJson(resumen as Map<String, dynamic>);

      // Si mientras tanto el usuario hizo un cambio, esta foto ya es vieja:
      // la siguiente consulta la corrige.
      if (cambiosAntes == _cambiosLocales) {
        final activas = [for (final j in r[3] as List) Orden.fromJson(j as Map<String, dynamic>, _platilloONull)];
        final ids = {for (final o in activas) o.id};
        // Las que ya no están activas se cerraron o cancelaron: se pide su estado final.
        final cerradas = <Orden>[];
        for (final o in _ordenes.where((o) => o.activa && !ids.contains(o.id)).toList()) {
          try {
            cerradas.add(Orden.fromJson(await a.get('/orders/${o.id}') as Map<String, dynamic>, _platilloONull));
          } on ApiException {
            _ordenes.remove(o);
          }
        }
        _integrar([...activas, ...cerradas], avisar: !_primeraCarga);
        _primeraCarga = false;
      }
      _errorConexion = null;
      notifyListeners();
    } on ApiException catch (e) {
      final mensaje = e.status == 401 ? 'Tu sesión venció. Sal y vuelve a entrar.' : e.mensaje;
      if (lanzarError) throw ReglaNegocioException(mensaje);
      if (_errorConexion != mensaje) {
        _errorConexion = mensaje;
        notifyListeners();
      }
    } finally {
      _consultando = false;
    }
  }

  bool get _puedeVerVentas => _usuario?.rol == Rol.cajero || _usuario?.rol == Rol.gerente;

  Future<void> _actualizarResumen() async {
    final a = api;
    if (a == null || !_puedeVerVentas) return;
    try {
      _resumenRemoto = _resumenDesdeJson(await a.get('/reports/sales') as Map<String, dynamic>);
      notifyListeners();
    } on ApiException {
      // Se reintenta en la siguiente consulta.
    }
  }

  /// Ejecuta una llamada a la API y traduce sus errores a [ReglaNegocioException].
  Future<dynamic> _llamar(Future<dynamic> Function(ApiClient a) llamada) async {
    try {
      return await llamada(api!);
    } on ApiException catch (e) {
      throw ReglaNegocioException(e.mensaje);
    }
  }

  /// Integra la orden que regresó una acción y avisa a las pantallas.
  Orden _recibirOrden(dynamic json) {
    final orden = Orden.fromJson(json as Map<String, dynamic>, _platilloONull);
    _cambiosLocales++;
    _integrar([orden], avisar: true);
    notifyListeners();
    return orden;
  }

  /// Reemplaza o agrega órdenes y genera los avisos que correspondan a lo
  /// que cambió (nueva orden, platillo listo, cuenta solicitada...).
  void _integrar(List<Orden> nuevas, {required bool avisar}) {
    for (final nueva in nuevas) {
      final i = _ordenes.indexWhere((o) => o.id == nueva.id);
      final vieja = i < 0 ? null : _ordenes[i];
      if (avisar) _avisarCambios(vieja, nueva);
      if (i < 0) {
        _ordenes.add(nueva);
      } else {
        _ordenes[i] = nueva;
      }
    }
  }

  void _avisarCambios(Orden? vieja, Orden nueva) {
    final mesero = nueva.mesero.nombre.split(' ').first;
    if (vieja == null) {
      // Orden que este dispositivo no había visto (pudo avanzar entre dos consultas).
      if (nueva.estado == EstadoOrden.abierta) {
        _notificar('Nueva orden · Mesa ${nueva.mesa}', '${nueva.piezas} platillos de $mesero', rol: Rol.cocinero);
      } else if (nueva.estado == EstadoOrden.porCobrar) {
        _notificar('Cuenta solicitada · Mesa ${nueva.mesa}', 'Total ${pesos(nueva.total)}', rol: Rol.cajero);
      }
      return;
    }
    final antes = {for (final i in vieja.items) i.id: i.estado};
    final agregados = nueva.items.where((i) => !antes.containsKey(i.id)).fold<int>(0, (s, i) => s + i.cantidad);
    if (agregados > 0) {
      _notificar('Orden actualizada · Mesa ${nueva.mesa}', 'Se agregaron $agregados platillos', rol: Rol.cocinero);
    }
    var nuevosListos = 0;
    for (final item in nueva.items) {
      final previo = antes[item.id];
      if (item.estado == EstadoItem.listo && previo != null && previo != EstadoItem.listo) {
        nuevosListos++;
        _notificar('Mesa ${nueva.mesa} · platillo listo', '${item.platillo.nombre} ×${item.cantidad}',
            usuarioId: nueva.mesero.id);
      }
    }
    if (nuevosListos > 0 && nueva.lista && !vieja.lista && nueva.itemsVigentes.length > 1) {
      _notificar('Mesa ${nueva.mesa} · orden completa', 'Todo está listo para servir', usuarioId: nueva.mesero.id);
    }
    if (vieja.estado == EstadoOrden.abierta && nueva.estado == EstadoOrden.porCobrar) {
      _notificar('Cuenta solicitada · Mesa ${nueva.mesa}', 'Total ${pesos(nueva.total)}', rol: Rol.cajero);
    }
  }

  IconData _iconoCategoria(int id) {
    for (final c in categoriasDemo) {
      if (c.id == id) return c.icono;
    }
    return Icons.restaurant;
  }

  ResumenVentas _resumenDesdeJson(Map<String, dynamic> j) {
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    final metodos = (j['byMethod'] as Map<String, dynamic>?) ?? const {};
    return ResumenVentas(
      ordenes: (j['orders'] as num?)?.toInt() ?? 0,
      ventas: n(j['sales']),
      propinas: n(j['tips']),
      descuentos: n(j['discounts']),
      porMetodo: {for (final m in MetodoPago.values) m: n(metodos[m.apiValue])},
      platillos: {
        for (final p in ((j['topItems'] as List?) ?? const []).cast<Map<String, dynamic>>())
          p['name'] as String: (p['quantity'] as num).toInt(),
      },
      porMesero: {
        for (final w in ((j['byWaiter'] as List?) ?? const []).cast<Map<String, dynamic>>())
          w['name'] as String: n(w['total']),
      },
    );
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
