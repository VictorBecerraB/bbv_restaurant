import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Error que regresa la API (`{ "error": { "code", "message" } }`) o un
/// problema de conexión. El mensaje se muestra tal cual al usuario.
class ApiException implements Exception {
  final int status;
  final String codigo;
  final String mensaje;

  const ApiException(this.status, this.codigo, this.mensaje);

  bool get sinConexion => status == 0;

  @override
  String toString() => mensaje;
}

/// Cliente de la API REST (ver docs/API.md y backend/).
///
/// Guarda el token JWT después del login y lo manda en cada petición.
class ApiClient {
  /// URL base. Se cambia al compilar:
  ///   flutter run -d chrome --dart-define=API_URL=http://192.168.1.50:3000/api/v1
  /// En el emulador de Android la máquina anfitriona es 10.0.2.2.
  static const String urlPorDefecto =
      String.fromEnvironment('API_URL', defaultValue: 'http://localhost:3000/api/v1');

  ApiClient({String? baseUrl, http.Client? cliente, this.timeout = const Duration(seconds: 8)})
      : baseUrl = baseUrl ?? urlPorDefecto,
        _http = cliente ?? http.Client();

  final String baseUrl;
  final Duration timeout;
  final http.Client _http;
  String? _token;

  bool get autenticado => _token != null;

  void cerrarSesion() => _token = null;

  /// POST /auth/login. Regresa el objeto `user` y guarda el token.
  Future<Map<String, dynamic>> login(String usuario, String pin) async {
    final r = await post('/auth/login', {'username': usuario.trim().toLowerCase(), 'pin': pin}) as Map<String, dynamic>;
    _token = r['token'] as String;
    return r['user'] as Map<String, dynamic>;
  }

  Future<dynamic> get(String ruta) => _enviar('GET', ruta);
  Future<dynamic> post(String ruta, [Object? cuerpo]) => _enviar('POST', ruta, cuerpo);
  Future<dynamic> patch(String ruta, Object cuerpo) => _enviar('PATCH', ruta, cuerpo);
  Future<dynamic> delete(String ruta, [Object? cuerpo]) => _enviar('DELETE', ruta, cuerpo);

  Future<dynamic> _enviar(String metodo, String ruta, [Object? cuerpo]) async {
    final req = http.Request(metodo, Uri.parse('$baseUrl$ruta'));
    req.headers['Content-Type'] = 'application/json';
    if (_token != null) req.headers['Authorization'] = 'Bearer $_token';
    if (cuerpo != null) req.body = jsonEncode(cuerpo);

    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(timeout));
    } on TimeoutException {
      throw const ApiException(0, 'timeout', 'El servidor no respondió. Revisa tu conexión.');
    } catch (_) {
      throw const ApiException(0, 'sin_conexion',
          'No se pudo conectar con el servidor. ¿Está corriendo la API (npm start en backend/)?');
    }

    final texto = utf8.decode(res.bodyBytes);
    final datos = texto.isEmpty ? null : jsonDecode(texto);
    if (res.statusCode >= 200 && res.statusCode < 300) return datos;

    final error = datos is Map<String, dynamic> ? datos['error'] : null;
    if (error is Map<String, dynamic>) {
      throw ApiException(res.statusCode, '${error['code']}', '${error['message']}');
    }
    throw ApiException(res.statusCode, 'http_${res.statusCode}', 'Error del servidor (${res.statusCode})');
  }
}
