import 'package:flutter/material.dart';

import '../models/usuario.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';

/// Avisos del sistema: platillos listos, órdenes nuevas, cuentas solicitadas.
class NotificacionesScreen extends StatelessWidget {
  final Usuario usuario;

  const NotificacionesScreen({super.key, required this.usuario});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final lista = store.notificacionesPara(usuario);

    return Scaffold(
      appBar: AppBar(
        title: Text('Notificaciones', style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            key: const Key('marcar_leidas'),
            onPressed: store.noLeidas(usuario) == 0 ? null : () => store.marcarLeidas(usuario),
            child: const Text('Marcar leídas'),
          ),
        ],
      ),
      body: lista.isEmpty
          ? Center(
              child: Text('No tienes notificaciones', style: texto.bodyLarge?.copyWith(color: AppColors.muted)),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: lista.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final n = lista[i];
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: n.leida ? Colors.white : AppColors.primary.withAlpha(18),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: n.leida ? AppColors.border : AppColors.primary.withAlpha(90)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(n.leida ? Icons.notifications_none : Icons.notifications_active,
                          color: n.leida ? AppColors.muted : AppColors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(n.titulo, style: texto.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                            Text(n.detalle, style: texto.bodyMedium),
                          ],
                        ),
                      ),
                      Text(hora(n.fecha), style: texto.bodySmall?.copyWith(color: AppColors.muted)),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
