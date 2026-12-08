import '../models/usuario.dart';
import 'api_client.dart';

class AuthException implements Exception {
  final String mensaje;
  const AuthException(this.mensaje);

  @override
  String toString() => mensaje;
}

/// Servicio de autenticación.
///
/// Con [api] valida contra el backend:
///   POST /api/v1/auth/login  { "username": "...", "pin": "..." }
///   -> 200 { "token": "<JWT>", "refreshToken": "...", "user": {...} }
/// Sin [api] (modo demo) valida contra los usuarios de prueba locales.
class AuthService {
  AuthService({this.api});

  final ApiClient? api;

  static const Map<String, ({String pin, Usuario usuario})> _usuariosDemo = {
    'luis': (
      pin: '1234',
      usuario: Usuario(id: 3, nombre: 'Luis Hernández', usuario: 'luis', rol: Rol.mesero),
    ),
    'carla': (
      pin: '2222',
      usuario: Usuario(id: 5, nombre: 'Carla Méndez', usuario: 'carla', rol: Rol.mesero),
    ),
    'ana': (
      pin: '4321',
      usuario: Usuario(id: 4, nombre: 'Ana Ramírez', usuario: 'ana', rol: Rol.cajero),
    ),
    'carlos': (
      pin: '1111',
      usuario: Usuario(id: 6, nombre: 'Carlos Pech', usuario: 'carlos', rol: Rol.cocinero),
    ),
    'admin': (
      pin: '0000',
      usuario: Usuario(id: 1, nombre: 'Víctor Becerra', usuario: 'admin', rol: Rol.gerente),
    ),
  };

  Future<Usuario> login(String usuario, String pin) async {
    final cliente = api;
    if (cliente != null) {
      try {
        return Usuario.fromJson(await cliente.login(usuario, pin));
      } on ApiException catch (e) {
        throw AuthException(e.status == 401 ? 'Usuario o PIN incorrectos' : e.mensaje);
      }
    }

    // Modo demo: simula la latencia de red.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    final entrada = _usuariosDemo[usuario.trim().toLowerCase()];
    if (entrada == null || entrada.pin != pin) {
      throw const AuthException('Usuario o PIN incorrectos');
    }
    return entrada.usuario;
  }

  void logout() => api?.cerrarSesion();
}
