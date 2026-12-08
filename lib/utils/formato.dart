/// Formatos de texto compartidos por las pantallas.
String pesos(double valor) => '\$${valor.toStringAsFixed(2)}';

String hora(DateTime fecha) =>
    '${fecha.hour.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')}';

/// "5 min", "1 h 05 min".
String duracion(Duration d) {
  final minutos = d.inMinutes < 0 ? 0 : d.inMinutes;
  if (minutos < 60) return '$minutos min';
  return '${minutos ~/ 60} h ${(minutos % 60).toString().padLeft(2, '0')} min';
}

double redondear(double valor) => (valor * 100).roundToDouble() / 100;
