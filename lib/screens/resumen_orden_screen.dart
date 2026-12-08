import 'package:flutter/material.dart';

import '../models/mesa.dart';
import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/orden_store.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/cantidad_stepper.dart';

/// Pantalla 4 del diseño: resumen de la orden y envío a cocina.
class ResumenOrdenScreen extends StatefulWidget {
  final Usuario usuario;
  final Mesa mesa;
  final List<LineaPedido> lineas;

  const ResumenOrdenScreen({
    super.key,
    required this.usuario,
    required this.mesa,
    required this.lineas,
  });

  @override
  State<ResumenOrdenScreen> createState() => _ResumenOrdenScreenState();
}

class _ResumenOrdenScreenState extends State<ResumenOrdenScreen> {
  late final List<LineaPedido> _lineas = List.of(widget.lineas);
  late int _comensales = widget.mesa.asientos < 2 ? widget.mesa.asientos : 2;
  bool _enviando = false;

  bool get _agregando => widget.mesa.ordenId != null;
  double get _subtotal => redondear(_lineas.fold(0.0, (s, l) => s + l.importe));

  void _cambiar(int indice, int delta) {
    final nueva = _lineas[indice].cantidad + delta;
    if (nueva > 20) return;
    setState(() {
      if (nueva <= 0) {
        _lineas.removeAt(indice);
      } else {
        _lineas[indice] = _lineas[indice].copyWith(cantidad: nueva);
      }
    });
    if (_lineas.isEmpty) Navigator.of(context).pop();
  }

  Future<void> _enviar() async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);
    setState(() => _enviando = true);
    try {
      if (_agregando) {
        await store.agregarItems(widget.mesa.ordenId!, _lineas);
      } else {
        await store.crearOrden(
          mesa: widget.mesa.numero,
          comensales: _comensales,
          mesero: widget.usuario,
          lineas: _lineas,
        );
      }
    } on ReglaNegocioException catch (e) {
      if (mounted) setState(() => _enviando = false);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.mensaje), behavior: SnackBarBehavior.floating));
      return;
    }
    navegador.popUntil((ruta) => ruta.isFirst);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(_agregando
            ? 'Platillos agregados a la mesa ${widget.mesa.numero}'
            : 'Orden enviada a cocina · Mesa ${widget.mesa.numero}'),
        behavior: SnackBarBehavior.floating,
      ));
  }

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mesa ${widget.mesa.numero}',
                style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text('Resumen de la orden', style: texto.bodySmall?.copyWith(color: AppColors.muted)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (!_agregando)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.people_outline, color: AppColors.muted),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Comensales')),
                  CantidadStepper(
                    cantidad: _comensales,
                    onMenos: _comensales > 1 ? () => setState(() => _comensales--) : null,
                    onMas: _comensales < widget.mesa.asientos + 4 ? () => setState(() => _comensales++) : null,
                    masKey: const Key('comensales_mas'),
                    menosKey: const Key('comensales_menos'),
                  ),
                ],
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primary.withAlpha(20),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: AppColors.primary),
                  SizedBox(width: 10),
                  Expanded(child: Text('Estos platillos se agregarán a la orden abierta de la mesa.')),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text('Platillos', style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          for (var i = 0; i < _lineas.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_lineas[i].platillo.nombre,
                            style: texto.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        if (_lineas[i].notas.isNotEmpty)
                          Text('“${_lineas[i].notas}”',
                              style: texto.bodySmall?.copyWith(
                                  color: AppColors.muted, fontStyle: FontStyle.italic)),
                        const SizedBox(height: 2),
                        Text(pesos(_lineas[i].importe),
                            style: texto.bodyMedium?.copyWith(
                                color: AppColors.primary, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  CantidadStepper(
                    cantidad: _lineas[i].cantidad,
                    onMas: () => _cambiar(i, 1),
                    onMenos: () => _cambiar(i, -1),
                    masKey: Key('resumen_mas_$i'),
                    menosKey: Key('resumen_menos_$i'),
                  ),
                ],
              ),
            ),
          const Divider(height: 32),
          Row(
            children: [
              Text('Subtotal', style: texto.titleMedium),
              const Spacer(),
              Text(pesos(_subtotal),
                  key: const Key('subtotal_resumen'),
                  style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('boton_enviar'),
            onPressed: _enviando ? null : _enviar,
            icon: _enviando
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send),
            label: Text(_agregando ? 'Agregar a la orden' : 'Enviar a cocina'),
          ),
        ],
      ),
    );
  }
}
