import 'dart:async';

import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../services/orden_store.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';

/// Pantalla 5 del diseño: cocina (KDS). Comandas en tiempo real, ordenadas por
/// hora, con semáforo de tiempo de espera y botones para marcar
/// "en preparación" y "listo". Modo oscuro para verse bien en cocina.
class CocinaTab extends StatefulWidget {
  const CocinaTab({super.key});

  /// Minutos a partir de los cuales la comanda pasa a amarillo y a rojo.
  static const int minutosAmarillo = 10;
  static const int minutosRojo = 15;

  static Color semaforo(Duration espera) {
    if (espera.inMinutes >= minutosRojo) return AppColors.cancelado;
    if (espera.inMinutes >= minutosAmarillo) return const Color(0xFFF59F00);
    return AppColors.libre;
  }

  @override
  State<CocinaTab> createState() => _CocinaTabState();
}

class _CocinaTabState extends State<CocinaTab> {
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    // Refresca los minutos de espera aunque no haya cambios en las órdenes.
    _reloj = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  Future<void> _ejecutar(Future<void> Function() accion) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await accion();
    } on ReglaNegocioException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.mensaje), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final comandas = store.ordenesCocina;

    int contar(EstadoItem e) => comandas.fold(0, (s, o) => s + o.itemsVigentes.where((i) => i.estado == e).length);

    return Container(
      color: AppColors.cocinaFondo,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                _Contador('Pendientes', contar(EstadoItem.pendiente), EstadoItem.pendiente.color),
                const SizedBox(width: 10),
                _Contador('En preparación', contar(EstadoItem.preparando), EstadoItem.preparando.color),
                const SizedBox(width: 10),
                _Contador('Listos', contar(EstadoItem.listo), EstadoItem.listo.color),
              ],
            ),
          ),
          Expanded(
            child: comandas.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle_outline, size: 64, color: AppColors.libre),
                        SizedBox(height: 12),
                        Text('Sin comandas pendientes',
                            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, c) {
                      final ancho = c.maxWidth < 380 ? c.maxWidth - 32 : 320.0;
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final o in comandas)
                              SizedBox(
                                width: ancho,
                                child: _Comanda(
                                  orden: o,
                                  espera: store.ahora.difference(o.creadaEn),
                                  onEstado: (item, estado) =>
                                      _ejecutar(() => store.cambiarEstadoItem(o.id, item.id, estado)),
                                  onIniciarTodo: () => _ejecutar(() => store.iniciarPreparacion(o.id)),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Contador extends StatelessWidget {
  final String titulo;
  final int valor;
  final Color color;

  const _Contador(this.titulo, this.valor, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: AppColors.cocinaTarjeta,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withAlpha(120)),
        ),
        child: Column(
          children: [
            Text('$valor', style: TextStyle(color: color, fontSize: 24, fontWeight: FontWeight.w800)),
            Text(titulo, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _Comanda extends StatelessWidget {
  final Orden orden;
  final Duration espera;
  final void Function(ItemOrden item, EstadoItem nuevo) onEstado;
  final VoidCallback onIniciarTodo;

  const _Comanda({
    required this.orden,
    required this.espera,
    required this.onEstado,
    required this.onIniciarTodo,
  });

  @override
  Widget build(BuildContext context) {
    final color = CocinaTab.semaforo(espera);
    final items = orden.itemsVigentes
        .where((i) =>
            i.estado == EstadoItem.pendiente ||
            i.estado == EstadoItem.preparando ||
            i.estado == EstadoItem.listo)
        .toList();
    final hayPendientes = items.any((i) => i.estado == EstadoItem.pendiente);

    return Container(
      key: Key('comanda_${orden.id}'),
      decoration: BoxDecoration(
        color: AppColors.cocinaTarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: color.withAlpha(50),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
            ),
            child: Row(
              children: [
                Text('Mesa ${orden.mesa}',
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                const Spacer(),
                Icon(Icons.timer_outlined, size: 18, color: color),
                const SizedBox(width: 4),
                Text(duracion(espera),
                    key: Key('espera_${orden.id}'),
                    style: TextStyle(color: color, fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Text(
              '#${orden.id} · ${orden.mesero.nombre.split(' ').first} · ${hora(orden.creadaEn)}',
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ),
          for (final i in items)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${i.cantidad} × ${i.platillo.nombre}',
                            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                        if (i.notas.isNotEmpty)
                          Text('⚠ ${i.notas}',
                              style: const TextStyle(
                                  color: Color(0xFFFFD43B), fontWeight: FontWeight.w700, fontSize: 13)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _accion(i),
                ],
              ),
            ),
          const SizedBox(height: 12),
          if (hayPendientes)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: OutlinedButton(
                key: Key('iniciar_todo_${orden.id}'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                  minimumSize: const Size.fromHeight(40),
                ),
                onPressed: onIniciarTodo,
                child: const Text('Preparar toda la comanda'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _accion(ItemOrden i) {
    switch (i.estado) {
      case EstadoItem.pendiente:
        return FilledButton(
          key: Key('preparar_${i.id}'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 40),
            backgroundColor: EstadoItem.preparando.color,
          ),
          onPressed: () => onEstado(i, EstadoItem.preparando),
          child: const Text('Preparar'),
        );
      case EstadoItem.preparando:
        return FilledButton(
          key: Key('listo_${i.id}'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 40),
            backgroundColor: EstadoItem.listo.color,
          ),
          onPressed: () => onEstado(i, EstadoItem.listo),
          child: const Text('Listo'),
        );
      default:
        return const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.libre, size: 20),
              SizedBox(width: 4),
              Text('Listo', style: TextStyle(color: AppColors.libre, fontWeight: FontWeight.w700)),
            ],
          ),
        );
    }
  }
}
