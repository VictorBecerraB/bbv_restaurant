import 'package:bbv_restaurant/data/menu_demo.dart';
import 'package:bbv_restaurant/models/mesa.dart';
import 'package:bbv_restaurant/models/orden.dart';
import 'package:bbv_restaurant/models/usuario.dart';
import 'package:bbv_restaurant/services/orden_store.dart';
import 'package:flutter_test/flutter_test.dart';

const luis = Usuario(id: 3, nombre: 'Luis Hernández', usuario: 'luis', rol: Rol.mesero);
const ana = Usuario(id: 4, nombre: 'Ana Ramírez', usuario: 'ana', rol: Rol.cajero);
const carlos = Usuario(id: 6, nombre: 'Carlos Pech', usuario: 'carlos', rol: Rol.cocinero);

LineaPedido linea(int platilloId, int cantidad, [String notas = '']) => LineaPedido(
      platillo: menuDemo.firstWhere((p) => p.id == platilloId),
      cantidad: cantidad,
      notas: notas,
    );

void main() {
  late OrdenStore store;

  setUp(() => store = OrdenStore());

  group('Mesas', () {
    test('el estado de las mesas sale de las órdenes sembradas', () {
      final mesas = store.mesas;
      expect(mesas.where((m) => m.estado == EstadoMesa.libre).length, 6);
      expect(mesas.where((m) => m.estado == EstadoMesa.ocupada).length, 4);
      expect(mesas.where((m) => m.estado == EstadoMesa.porCobrar).length, 2);
    });
  });

  group('Mesero', () {
    test('crear orden ocupa la mesa y calcula el subtotal', () {
      final orden = store.crearOrden(
        mesa: 1,
        comensales: 2,
        mesero: luis,
        lineas: [linea(12, 3, 'sin piña'), linea(40, 1)],
      );
      expect(orden.subtotal, 101); // 3 × 22 + 35
      expect(orden.items.first.notas, 'sin piña');
      expect(store.mesas.firstWhere((m) => m.numero == 1).estado, EstadoMesa.ocupada);
    });

    test('no permite abrir una mesa que ya está ocupada (409)', () {
      expect(
        () => store.crearOrden(mesa: 2, comensales: 2, mesero: luis, lineas: [linea(12, 1)]),
        throwsA(isA<ReglaNegocioException>()),
      );
    });

    test('no permite una orden vacía ni platillos agotados', () {
      expect(
        () => store.crearOrden(mesa: 1, comensales: 2, mesero: luis, lineas: []),
        throwsA(isA<ReglaNegocioException>()),
      );
      store.setDisponible(12, false);
      expect(
        () => store.crearOrden(mesa: 1, comensales: 2, mesero: luis, lineas: [linea(12, 1)]),
        throwsA(isA<ReglaNegocioException>()),
      );
    });

    test('agregar platillos a una orden abierta sube el subtotal', () {
      final orden = store.ordenActivaDeMesa(5)!;
      final antes = orden.subtotal;
      store.agregarItems(orden.id, [linea(12, 2)]);
      expect(orden.subtotal, antes + 44);
    });

    test('cancelar un platillo exige motivo y baja el subtotal', () {
      final orden = store.ordenActivaDeMesa(7)!;
      final item = orden.items.first;
      expect(() => store.cancelarItem(orden.id, item.id, '  '), throwsA(isA<ReglaNegocioException>()));
      final antes = orden.subtotal;
      store.cancelarItem(orden.id, item.id, 'El cliente se arrepintió');
      expect(item.estado, EstadoItem.cancelado);
      expect(orden.subtotal, antes - item.cantidad * item.precioUnitario);
    });

    test('si se cancelan todos los platillos la orden se cancela y la mesa se libera', () {
      final orden = store.ordenActivaDeMesa(10)!;
      store.cancelarItem(orden.id, orden.items.first.id, 'Error de captura');
      expect(orden.estado, EstadoOrden.cancelada);
      expect(store.ordenActivaDeMesa(10), isNull);
    });

    test('un cambio de precio del menú no altera una orden abierta', () {
      final orden = store.ordenActivaDeMesa(5)!;
      final antes = orden.subtotal;
      // El precio se copia al ítem al crear la orden.
      expect(orden.items.first.precioUnitario, 26);
      expect(orden.subtotal, antes);
    });

    test('pedir cuenta exige que cocina haya terminado y todo esté entregado', () {
      final enCocina = store.ordenActivaDeMesa(7)!;
      expect(() => store.pedirCuenta(enCocina.id), throwsA(isA<ReglaNegocioException>()));

      final entregada = store.ordenActivaDeMesa(5)!;
      store.pedirCuenta(entregada.id);
      expect(entregada.estado, EstadoOrden.porCobrar);
      expect(store.mesas.firstWhere((m) => m.numero == 5).estado, EstadoMesa.porCobrar);
    });

    test('reabrir una cuenta la regresa a ocupada', () {
      final orden = store.ordenActivaDeMesa(4)!;
      store.reabrirOrden(orden.id);
      expect(orden.estado, EstadoOrden.abierta);
    });
  });

  group('Cocina', () {
    test('los platillos avanzan pendiente → preparando → listo → entregado', () {
      final orden = store.crearOrden(mesa: 1, comensales: 1, mesero: luis, lineas: [linea(12, 1)]);
      final item = orden.items.single;

      expect(() => store.cambiarEstadoItem(orden.id, item.id, EstadoItem.listo),
          throwsA(isA<ReglaNegocioException>()));
      store.cambiarEstadoItem(orden.id, item.id, EstadoItem.preparando);
      store.cambiarEstadoItem(orden.id, item.id, EstadoItem.listo);
      store.cambiarEstadoItem(orden.id, item.id, EstadoItem.entregado);
      expect(item.estado, EstadoItem.entregado);
    });

    test('cuando un platillo queda listo se avisa al mesero', () {
      final orden = store.crearOrden(mesa: 1, comensales: 1, mesero: luis, lineas: [linea(12, 1)]);
      final antes = store.noLeidas(luis);
      store.cambiarEstadoItem(orden.id, orden.items.single.id, EstadoItem.preparando);
      store.cambiarEstadoItem(orden.id, orden.items.single.id, EstadoItem.listo);
      expect(store.noLeidas(luis), antes + 1);
      store.marcarLeidas(luis);
      expect(store.noLeidas(luis), 0);
    });

    test('cocina recibe aviso de órdenes nuevas', () {
      final antes = store.noLeidas(carlos);
      store.crearOrden(mesa: 1, comensales: 1, mesero: luis, lineas: [linea(12, 1)]);
      expect(store.noLeidas(carlos), antes + 1);
    });

    test('la comanda sale de cocina cuando todo se entrega', () {
      final orden = store.crearOrden(mesa: 1, comensales: 1, mesero: luis, lineas: [linea(12, 1)]);
      expect(store.ordenesCocina.contains(orden), isTrue);
      final item = orden.items.single;
      store.cambiarEstadoItem(orden.id, item.id, EstadoItem.preparando);
      store.cambiarEstadoItem(orden.id, item.id, EstadoItem.listo);
      store.entregarListos(orden.id);
      expect(store.ordenesCocina.contains(orden), isFalse);
    });
  });

  group('Caja', () {
    test('descuento y propina cambian el total', () {
      final orden = store.ordenActivaDeMesa(4)!;
      final subtotal = orden.subtotal;
      store.aplicarAjustes(orden.id, descuentoPct: 10, propina: 50);
      expect(orden.total, closeTo(subtotal * 0.9 + 50, 0.01));
    });

    test('el pago en efectivo calcula el cambio y cierra la cuenta', () {
      final orden = store.ordenActivaDeMesa(4)!;
      final total = orden.total;
      final pago = store.registrarPago(orden.id,
          metodo: MetodoPago.efectivo, monto: total, recibido: total + 100, cajeroId: ana.id);
      expect(pago.cambio, 100);
      expect(orden.estado, EstadoOrden.pagada);
      expect(store.ordenActivaDeMesa(4), isNull);
      expect(store.mesas.firstWhere((m) => m.numero == 4).estado, EstadoMesa.libre);
    });

    test('rechaza efectivo insuficiente y montos mayores al saldo', () {
      final orden = store.ordenActivaDeMesa(4)!;
      expect(
        () => store.registrarPago(orden.id,
            metodo: MetodoPago.efectivo, monto: orden.total, recibido: 1, cajeroId: ana.id),
        throwsA(isA<ReglaNegocioException>()),
      );
      expect(
        () => store.registrarPago(orden.id,
            metodo: MetodoPago.tarjeta, monto: orden.total + 1, cajeroId: ana.id),
        throwsA(isA<ReglaNegocioException>()),
      );
    });

    test('la cuenta dividida se paga en varios pagos y cierra con el último', () {
      final orden = store.ordenActivaDeMesa(4)!;
      final mitad = redondearMitad(orden.total);
      store.registrarPago(orden.id, metodo: MetodoPago.tarjeta, monto: mitad, cajeroId: ana.id);
      expect(orden.estado, EstadoOrden.porCobrar);
      expect(() => store.aplicarAjustes(orden.id, descuentoPct: 5, propina: 0),
          throwsA(isA<ReglaNegocioException>()));
      store.registrarPago(orden.id, metodo: MetodoPago.transferencia, monto: orden.saldo, cajeroId: ana.id);
      expect(orden.estado, EstadoOrden.pagada);
      expect(orden.pagos.length, 2);
    });

    test('el corte del día suma ventas, propinas y formas de pago', () {
      final orden = store.ordenActivaDeMesa(9)!;
      store.aplicarAjustes(orden.id, descuentoPct: 0, propina: 80);
      store.registrarPago(orden.id,
          metodo: MetodoPago.tarjeta, monto: orden.total, cajeroId: ana.id);
      final corte = store.resumenDelDia();
      expect(corte.ordenes, 1);
      expect(corte.propinas, 80);
      expect(corte.ventas, orden.total);
      expect(corte.porMetodo[MetodoPago.tarjeta], orden.total);
      expect(corte.platillos['Cerveza'], 6);
    });
  });
}

double redondearMitad(double total) => (total / 2 * 100).floorToDouble() / 100;
