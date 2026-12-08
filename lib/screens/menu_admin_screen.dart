import 'package:flutter/material.dart';

import '../services/orden_store.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';

/// Gerente: agota o vuelve a habilitar platillos. Los meseros ven el cambio
/// al instante (evento `menu.updated`).
class MenuAdminScreen extends StatelessWidget {
  const MenuAdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Disponibilidad del menú', style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          for (final c in store.categorias) ...[
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Row(
                children: [
                  Icon(c.icono, size: 20, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Text(c.nombre, style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            for (final p in store.platillosDe(c.id))
              SwitchListTile(
                key: Key('disponible_${p.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(p.nombre),
                subtitle: Text('${pesos(p.precio)} · ${p.disponible ? 'Disponible' : 'Agotado'}'),
                value: p.disponible,
                onChanged: (v) async {
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await store.setDisponible(p.id, v);
                  } on ReglaNegocioException catch (e) {
                    messenger
                      ..hideCurrentSnackBar()
                      ..showSnackBar(SnackBar(content: Text(e.mensaje), behavior: SnackBarBehavior.floating));
                  }
                },
              ),
          ],
        ],
      ),
    );
  }
}
