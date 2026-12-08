import 'package:flutter/material.dart';

import 'models/usuario.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_client.dart';
import 'services/orden_store.dart';
import 'services/store_scope.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const BBVRestaurantApp());
}

/// Sin servidor: `flutter run -d chrome --dart-define=DEMO=true`.
const bool modoDemo = bool.fromEnvironment('DEMO');

/// App de comandas de Tacos Brothers.
/// Entrega final: toma de órdenes, cocina (KDS), caja y notificaciones,
/// conectada a la API REST de backend/.
class BBVRestaurantApp extends StatefulWidget {
  /// Store a usar; si se omite se crea uno conectado a la API (o en modo
  /// demo con `--dart-define=DEMO=true`). Las pruebas pasan uno en memoria.
  final OrdenStore? store;

  const BBVRestaurantApp({super.key, this.store});

  @override
  State<BBVRestaurantApp> createState() => _BBVRestaurantAppState();
}

class _BBVRestaurantAppState extends State<BBVRestaurantApp> {
  late final OrdenStore _store = widget.store ?? OrdenStore(api: modoDemo ? null : ApiClient());

  @override
  void dispose() {
    if (widget.store == null) _store.dispose();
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
