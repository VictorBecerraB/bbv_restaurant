import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/etiqueta_estado.dart';
import 'cobro_screen.dart';
import 'corte_caja_screen.dart';

/// Caja: cuentas por cobrar (las que pidió el mesero), cuentas en curso y
/// acceso al corte de caja.
class CajaTab extends StatelessWidget {
  final Usuario usuario;

  const CajaTab({super.key, required this.usuario});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final porCobrar = store.ordenesPorCobrar;
    final enCurso = store.ordenesEnCurso;
    final resumen = store.resumenDelDia();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AppColors.dark, borderRadius: BorderRadius.circular(18)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Vendido hoy', style: TextStyle(color: Colors.white70)),
                    Text(pesos(resumen.ventas),
                        key: const Key('caja_vendido'),
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800)),
                    Text('${resumen.ordenes} cuentas cobradas', style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
              FilledButton(
                key: const Key('boton_corte'),
                style: FilledButton.styleFrom(minimumSize: const Size(120, 44)),
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const CorteCajaScreen()),
                ),
                child: const Text('Corte de caja'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text('Por cobrar', style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (porCobrar.isEmpty)
          Text('No hay cuentas por cobrar.', style: texto.bodyMedium?.copyWith(color: AppColors.muted)),
        for (final o in porCobrar)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: Key('cobrar_${o.id}'),
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => CobroScreen(usuario: usuario, ordenId: o.id),
                )),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.porCobrar.withAlpha(120), width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Mesa ${o.mesa}',
                                style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                            Text(
                              '${o.mesero.nombre.split(' ').first} · ${o.comensales} comensales · '
                              '${duracion(store.ahora.difference(o.creadaEn))}',
                              style: texto.bodySmall?.copyWith(color: AppColors.muted),
                            ),
                            if (o.pagos.isNotEmpty)
                              Text('Pagado ${pesos(o.pagado)} · saldo ${pesos(o.saldo)}',
                                  style: texto.bodySmall?.copyWith(color: AppColors.porCobrar)),
                          ],
                        ),
                      ),
                      Text(pesos(o.total), style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const Icon(Icons.chevron_right, color: AppColors.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 18),
        Text('En curso', style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        Text('Todavía no piden la cuenta', style: texto.bodySmall?.copyWith(color: AppColors.muted)),
        const SizedBox(height: 8),
        if (enCurso.isEmpty)
          Text('Sin cuentas en curso.', style: texto.bodyMedium?.copyWith(color: AppColors.muted)),
        for (final o in enCurso)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Text('Mesa ${o.mesa}', style: texto.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                EtiquetaEstado(
                  texto: o.enCocina ? 'En cocina' : 'Servida',
                  color: o.enCocina ? EstadoItem.preparando.color : EstadoItem.entregado.color,
                ),
                const Spacer(),
                Text(pesos(o.total), style: texto.bodyLarge),
              ],
            ),
          ),
      ],
    );
  }
}
