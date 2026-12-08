import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/etiqueta_estado.dart';
import 'orden_detalle_screen.dart';

/// "Mis órdenes": órdenes activas del mesero (el gerente ve todas).
class OrdenesTab extends StatelessWidget {
  final Usuario usuario;

  const OrdenesTab({super.key, required this.usuario});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final ordenes = usuario.rol == Rol.mesero ? store.ordenesDeMesero(usuario.id) : store.ordenesActivas;

    if (ordenes.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.receipt_long, size: 56, color: AppColors.primary),
              const SizedBox(height: 16),
              Text('Sin órdenes activas', style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('Cuando abras una mesa, su orden aparecerá aquí con el estado en cocina.',
                  textAlign: TextAlign.center, style: texto.bodyMedium?.copyWith(color: AppColors.muted)),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      itemCount: ordenes.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final o = ordenes[i];
        final listos = o.itemsVigentes
            .where((x) => x.estado == EstadoItem.listo || x.estado == EstadoItem.entregado)
            .length;
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            key: Key('orden_${o.id}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => OrdenDetalleScreen(usuario: usuario, ordenId: o.id),
            )),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('Mesa ${o.mesa}',
                                style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                            const SizedBox(width: 8),
                            EtiquetaEstado(texto: o.estado.etiqueta, color: o.estado.color),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${o.mesero.nombre.split(' ').first} · $listos de ${o.itemsVigentes.length} platillos listos · '
                          '${duracion(store.ahora.difference(o.creadaEn))}',
                          style: texto.bodySmall?.copyWith(color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Text(pesos(o.total), style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
