import 'package:bbv_restaurant/main.dart';
import 'package:bbv_restaurant/services/orden_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pantalla grande para que todo el contenido de las listas esté construido.
void pantallaGrande(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> iniciarSesion(WidgetTester tester, String usuario, String pin) async {
  pantallaGrande(tester);
  await tester.pumpWidget(BBVRestaurantApp(store: OrdenStore()));
  await tester.enterText(find.byKey(const Key('campo_usuario')), usuario);
  await tester.enterText(find.byKey(const Key('campo_pin')), pin);
  await tester.tap(find.byKey(const Key('boton_login')));
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<void> tocar(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('El mesero toma una orden y la envía a cocina', (tester) async {
    await iniciarSesion(tester, 'luis', '1234');

    await tocar(tester, const Key('boton_nueva_orden'));
    await tocar(tester, const Key('elegir_mesa_1'));

    await tocar(tester, const Key('mas_12'));
    await tocar(tester, const Key('mas_12'));
    await tocar(tester, const Key('mas_12'));
    await tocar(tester, const Key('nota_12'));
    await tester.enterText(find.byKey(const Key('campo_nota')), 'sin piña');
    await tocar(tester, const Key('guardar_nota'));
    await tocar(tester, const Key('categoria_3'));
    await tocar(tester, const Key('mas_40'));

    expect(find.text('Ver resumen · 4 platillos · \$101.00'), findsOneWidget);
    await tocar(tester, const Key('boton_resumen'));

    expect(find.text('“sin piña”'), findsOneWidget);
    expect(find.byKey(const Key('subtotal_resumen')), findsOneWidget);
    await tocar(tester, const Key('boton_enviar'));

    expect(find.text('Orden enviada a cocina · Mesa 1'), findsOneWidget);
    // La mesa 1 ya no está libre: pasó de 6 a 5 libres.
    expect(find.text('5'), findsWidgets);
  });

  testWidgets('Pedir la cuenta desde el detalle de la orden', (tester) async {
    await iniciarSesion(tester, 'luis', '1234');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Órdenes')));
    await tester.pumpAndSettle();
    await tocar(tester, const Key('orden_1003')); // mesa 5, todo entregado
    await tocar(tester, const Key('boton_pedir_cuenta'));

    expect(find.text('Cuenta solicitada: caja ya la puede cobrar'), findsOneWidget);
    expect(find.text('Por cobrar'), findsWidgets);
  });

  testWidgets('No se puede pedir la cuenta si hay platillos en cocina', (tester) async {
    await iniciarSesion(tester, 'luis', '1234');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Órdenes')));
    await tester.pumpAndSettle();
    await tocar(tester, const Key('orden_1001')); // mesa 2, en cocina
    await tocar(tester, const Key('boton_pedir_cuenta'));

    expect(find.text('Aún hay platillos en cocina'), findsOneWidget);
  });

  testWidgets('La campana muestra los avisos sin leer y se pueden marcar', (tester) async {
    await iniciarSesion(tester, 'luis', '1234');

    expect(
      find.descendant(of: find.byKey(const Key('boton_notificaciones')), matching: find.text('1')),
      findsOneWidget,
    );
    await tocar(tester, const Key('boton_notificaciones'));
    expect(find.text('Mesa 2 · platillo listo'), findsOneWidget);
    await tocar(tester, const Key('marcar_leidas'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(const Key('boton_notificaciones')), matching: find.text('1')),
      findsNothing,
    );
  });

  testWidgets('Cocina ve las comandas y avanza un platillo a listo', (tester) async {
    await iniciarSesion(tester, 'carlos', '1111');

    // El cocinero solo ve Cocina y Perfil.
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Cocina')), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Mesas')), findsNothing);

    expect(find.byKey(const Key('comanda_1004')), findsOneWidget); // mesa 7
    await tocar(tester, const Key('preparar_8'));
    expect(find.byKey(const Key('listo_8')), findsOneWidget);
    await tocar(tester, const Key('listo_8'));
    expect(find.byKey(const Key('listo_8')), findsNothing);
  });

  testWidgets('Caja cobra una cuenta en efectivo y muestra el ticket', (tester) async {
    await iniciarSesion(tester, 'ana', '4321');

    await tocar(tester, const Key('cobrar_1002')); // mesa 4: \$397
    await tocar(tester, const Key('descuento_10'));
    await tocar(tester, const Key('propina_10'));
    // 397 - 10% = 357.30 + propina 10% (35.73) = 393.03
    expect(find.text('\$393.03'), findsWidgets);

    await tocar(tester, const Key('boton_exacto'));
    await tocar(tester, const Key('boton_cobrar'));

    expect(find.text('Ticket · Mesa 4'), findsOneWidget);
    await tocar(tester, const Key('cerrar_ticket'));

    expect(find.byKey(const Key('cobrar_1002')), findsNothing);
    expect(find.byKey(const Key('cobrar_1005')), findsOneWidget); // mesa 9 sigue por cobrar
  });

  testWidgets('Caja no deja cobrar si el efectivo no alcanza', (tester) async {
    await iniciarSesion(tester, 'ana', '4321');

    await tocar(tester, const Key('cobrar_1002'));
    await tester.enterText(find.byKey(const Key('campo_recibido')), '100');
    await tester.pump();

    expect(find.byKey(const Key('texto_cambio')), findsOneWidget);
    final boton = tester.widget<FilledButton>(find.byKey(const Key('boton_cobrar')));
    expect(boton.onPressed, isNull);
  });

  testWidgets('El gerente agota un platillo y el mesero ya no puede pedirlo', (tester) async {
    await iniciarSesion(tester, 'admin', '0000');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Perfil')));
    await tester.pumpAndSettle();
    await tocar(tester, const Key('boton_menu_admin'));
    await tocar(tester, const Key('disponible_12'));
    expect(find.text('\$22.00 · Agotado'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Mesas')));
    await tester.pumpAndSettle();
    await tocar(tester, const Key('boton_nueva_orden'));
    await tocar(tester, const Key('elegir_mesa_1'));
    expect(find.text('Agotado'), findsWidgets);
    expect(find.byKey(const Key('mas_12')), findsNothing);
  });
}
