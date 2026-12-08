import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bbv_restaurant/models/mesa.dart';
import 'package:bbv_restaurant/models/orden.dart';
import 'package:bbv_restaurant/services/api_client.dart';
import 'package:bbv_restaurant/services/auth_service.dart';
import 'package:bbv_restaurant/services/orden_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Prueba de punta a punta: levanta el backend real (backend/, base en
/// memoria) y recorre el flujo mesero → cocina → caja con la app en modo API.
/// Se omite si no hay Node o no se corrió `npm install` en backend/.
void main() {
  final listo = File('backend/node_modules/express/package.json').existsSync() && _hayNode();
  Process? servidor;
  late String url;

  setUpAll(() async {
    if (!listo) return;
    final puerto = 4000 + Random().nextInt(2000);
    url = 'http://127.0.0.1:$puerto/api/v1';
    servidor = await Process.start(
      'node',
      ['--no-warnings', 'src/server.js'],
      workingDirectory: 'backend',
      environment: {'PORT': '$puerto', 'DB_FILE': ':memory:', 'JWT_SECRET': 'prueba'},
    );
    servidor!.stdout.transform(utf8.decoder).listen((_) {});
    servidor!.stderr.transform(utf8.decoder).listen((_) {});
    final cliente = HttpClient();
    for (var i = 0; i < 50; i++) {
      try {
        final r = await (await cliente.getUrl(Uri.parse('$url/health'))).close();
        await r.drain<void>();
        if (r.statusCode == 200) break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    cliente.close();
  });

  tearDownAll(() => servidor?.kill());

  Future<OrdenStore> sesion(String usuario, String pin) async {
    final store = OrdenStore(api: ApiClient(baseUrl: url), intervalo: const Duration(hours: 1));
    addTearDown(store.dispose);
    await store.iniciarSesion(usuario, pin);
    return store;
  }

  LineaPedido linea(OrdenStore s, int id, int cantidad, [String notas = '']) =>
      LineaPedido(platillo: s.menu.firstWhere((p) => p.id == id), cantidad: cantidad, notas: notas);

  test('PIN incorrecto o servidor caído dan un error claro', () async {
    final store = OrdenStore(api: ApiClient(baseUrl: url));
    addTearDown(store.dispose);
    await expectLater(store.iniciarSesion('luis', '9999'),
        throwsA(isA<AuthException>().having((e) => e.mensaje, 'mensaje', 'Usuario o PIN incorrectos')));

    final caido = OrdenStore(api: ApiClient(baseUrl: 'http://127.0.0.1:1/api/v1'));
    addTearDown(caido.dispose);
    await expectLater(caido.iniciarSesion('luis', '1234'),
        throwsA(isA<AuthException>().having((e) => e.mensaje, 'mensaje', contains('No se pudo conectar'))));
  }, skip: !listo);

  test('flujo completo contra la API: mesero, cocina, caja y gerente', () async {
    final luis = await sesion('luis', '1234');
    final carla = await sesion('carla', '2222');
    final carlos = await sesion('carlos', '1111');
    final ana = await sesion('ana', '4321');
    final admin = await sesion('admin', '0000');

    // El menú y las mesas vienen de la base.
    expect(luis.mesas.length, 12);
    expect(luis.categorias.map((c) => c.nombre), contains('Tacos'));
    expect(luis.zonas, ['Salón', 'Terraza', 'Barra']);

    // Mesero: crea la orden de la mesa 3.
    final orden = await luis.crearOrden(
      mesa: 3,
      comensales: 2,
      mesero: luis.usuario!,
      lineas: [linea(luis, 12, 3, 'sin piña'), linea(luis, 41, 1)],
    );
    expect(orden.subtotal, 3 * 22 + 35);
    expect(orden.items.first.notas, 'sin piña');
    expect(luis.mesas.firstWhere((m) => m.numero == 3).estado, EstadoMesa.ocupada);

    // Otro mesero ve la mesa ocupada y no puede abrirla (409).
    await carla.refrescar();
    expect(carla.mesas.firstWhere((m) => m.numero == 3).estado, EstadoMesa.ocupada);
    await expectLater(
      carla.crearOrden(mesa: 3, comensales: 1, mesero: carla.usuario!, lineas: [linea(carla, 12, 1)]),
      throwsA(isA<ReglaNegocioException>()),
    );

    // Cocina recibe la comanda y su aviso.
    final avisosCocina = carlos.noLeidas(carlos.usuario!);
    await carlos.refrescar();
    expect(carlos.ordenesCocina.map((o) => o.id), contains(orden.id));
    expect(carlos.noLeidas(carlos.usuario!), avisosCocina + 1);
    await expectLater(
      carlos.cambiarEstadoItem(orden.id, orden.items.first.id, EstadoItem.listo),
      throwsA(isA<ReglaNegocioException>().having((e) => e.mensaje, 'mensaje', contains('Pendiente'))),
    );
    await carlos.iniciarPreparacion(orden.id);
    for (final item in carlos.ordenPorId(orden.id)!.items) {
      await carlos.cambiarEstadoItem(orden.id, item.id, EstadoItem.listo);
    }

    // El mesero recibe "platillo listo" y "orden completa", entrega y pide la cuenta.
    final avisosLuis = luis.noLeidas(luis.usuario!);
    await luis.refrescar();
    expect(luis.noLeidas(luis.usuario!), avisosLuis + 3);
    await luis.entregarListos(orden.id);
    await luis.pedirCuenta(orden.id);
    expect(luis.mesas.firstWhere((m) => m.numero == 3).estado, EstadoMesa.porCobrar);

    // Caja: descuento, propina y cuenta dividida (tarjeta + efectivo con cambio).
    await ana.refrescar();
    expect(ana.ordenesPorCobrar.map((o) => o.id), contains(orden.id));
    expect(ana.notificacionesPara(ana.usuario!).first.titulo, 'Cuenta solicitada · Mesa 3');
    await ana.aplicarAjustes(orden.id, descuentoPct: 10, propina: 20);
    final total = ana.ordenPorId(orden.id)!.total;
    expect(total, closeTo(101 * 0.9 + 20, 0.01));
    await ana.registrarPago(orden.id, metodo: MetodoPago.tarjeta, monto: 50, cajeroId: 0);
    await expectLater(
      ana.registrarPago(orden.id, metodo: MetodoPago.efectivo, monto: total - 50, recibido: 1, cajeroId: 0),
      throwsA(isA<ReglaNegocioException>()),
    );
    final pago = await ana.registrarPago(orden.id,
        metodo: MetodoPago.efectivo, monto: ana.ordenPorId(orden.id)!.saldo, recibido: 100, cajeroId: 0);
    expect(pago.cambio, closeTo(100 - (total - 50), 0.01));
    expect(ana.ordenPorId(orden.id)!.estado, EstadoOrden.pagada);
    expect(ana.mesas.firstWhere((m) => m.numero == 3).estado, EstadoMesa.libre);

    // Corte de caja desde GET /reports/sales.
    await ana.refrescar();
    final corte = ana.resumenDelDia();
    expect(corte.ordenes, 1);
    expect(corte.ventas, closeTo(total, 0.01));
    expect(corte.propinas, 20);
    expect(corte.platillos['Taco al pastor'], 3);

    // La mesa del mesero también se libera y su orden queda cerrada.
    await luis.refrescar();
    expect(luis.ordenPorId(orden.id)!.estado, EstadoOrden.pagada);
    expect(luis.mesas.firstWhere((m) => m.numero == 3).estado, EstadoMesa.libre);

    // Gerente agota un platillo y el mesero ya no puede pedirlo.
    await admin.setDisponible(13, false);
    await luis.refrescar();
    expect(luis.menu.firstWhere((p) => p.id == 13).disponible, isFalse);
    await expectLater(
      luis.crearOrden(mesa: 1, comensales: 1, mesero: luis.usuario!, lineas: [linea(luis, 13, 1)]),
      throwsA(isA<ReglaNegocioException>().having((e) => e.mensaje, 'mensaje', contains('no está disponible'))),
    );
    await admin.setDisponible(13, true);
  }, skip: !listo);

  test('cancelar todos los platillos cancela la orden y libera la mesa', () async {
    final luis = await sesion('luis', '1234');
    final orden = await luis.crearOrden(
        mesa: 6, comensales: 1, mesero: luis.usuario!, lineas: [linea(luis, 20, 1)]);
    await expectLater(luis.cancelarItem(orden.id, orden.items.single.id, ' '),
        throwsA(isA<ReglaNegocioException>()));
    await luis.cancelarItem(orden.id, orden.items.single.id, 'Error de captura');
    expect(luis.ordenPorId(orden.id)!.estado, EstadoOrden.cancelada);
    expect(luis.mesas.firstWhere((m) => m.numero == 6).estado, EstadoMesa.libre);
  }, skip: !listo);
}

bool _hayNode() {
  try {
    return Process.runSync('node', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}
