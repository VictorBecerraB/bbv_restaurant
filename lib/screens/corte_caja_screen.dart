import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';

/// Corte de caja: ventas del día, propinas, formas de pago, ventas por
/// mesero y platillos más vendidos (objetivo 4 de la propuesta).
class CorteCajaScreen extends StatelessWidget {
  const CorteCajaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final r = StoreScope.of(context).resumenDelDia();
    final texto = Theme.of(context).textTheme;
    final topPlatillos = r.platillos.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    Widget titulo(String t) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 8),
          child: Text(t, style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        );

    Widget fila(String a, String b, {Key? clave}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [Expanded(child: Text(a)), Text(b, key: clave, style: const TextStyle(fontWeight: FontWeight.w700))]),
        );

    return Scaffold(
      appBar: AppBar(title: Text('Corte de caja', style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ventas del día', style: TextStyle(color: Colors.white70)),
                Text(pesos(r.ventas),
                    key: const Key('corte_ventas'),
                    style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w800)),
                Text('${r.ordenes} cuentas cobradas', style: const TextStyle(color: Colors.white70)),
              ],
            ),
          ),
          titulo('Resumen'),
          fila('Propinas', pesos(r.propinas), clave: const Key('corte_propinas')),
          fila('Descuentos otorgados', pesos(r.descuentos)),
          titulo('Por forma de pago'),
          for (final m in MetodoPago.values) fila(m.etiqueta, pesos(r.porMetodo[m] ?? 0)),
          titulo('Por mesero'),
          if (r.porMesero.isEmpty) const Text('Sin ventas todavía'),
          for (final e in r.porMesero.entries) fila(e.key, pesos(e.value)),
          titulo('Platillos más vendidos'),
          if (topPlatillos.isEmpty) const Text('Sin ventas todavía'),
          for (final e in topPlatillos.take(10)) fila(e.key, '${e.value}'),
        ],
      ),
    );
  }
}
