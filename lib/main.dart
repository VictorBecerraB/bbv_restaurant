import 'package:flutter/material.dart';

import 'models/usuario.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/orden_store.dart';
import 'services/store_scope.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const BBVRestaurantApp());
}

/// App de comandas de Tacos Brothers.
/// Entrega final: toma de órdenes, cocina (KDS), caja y notificaciones.
class BBVRestaurantApp extends StatefulWidget {
  const BBVRestaurantApp({super.key});

  @override
  State<BBVRestaurantApp> createState() => _BBVRestaurantAppState();
}

class _BBVRestaurantAppState extends State<BBVRestaurantApp> {
  final OrdenStore _store = OrdenStore();

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: _store,
      child: MaterialApp(
        title: 'BBV Restaurant',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        initialRoute: LoginScreen.routeName,
        routes: {
          LoginScreen.routeName: (_) => const LoginScreen(),
        },
        onGenerateRoute: (settings) {
          if (settings.name == HomeScreen.routeName) {
            final usuario = settings.arguments as Usuario;
            return MaterialPageRoute(
              builder: (_) => HomeScreen(usuario: usuario),
            );
          }
          return null;
        },
      ),
    );
  }
}
