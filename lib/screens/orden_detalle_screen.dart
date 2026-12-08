import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/orden_store.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/etiqueta_estado.dart';
import 'tomar_orden_screen.dart';

/// Detalle de la orden de una mesa: estado de cada platillo, entregar,
/// cancelar con motivo, agregar platillos y pedir la cuenta.
class OrdenDetalleScreen extends StatelessWidget {
  final Usuario usuario;
  final int ordenId;

  const OrdenDetalleScreen({super.key, required this.usuario, required this.ordenId});

  bool get _puedeEditar => usuario.rol == Rol.mesero || usuario.rol == Rol.gerente;

  Future<void> _ejecutar(BuildContext context, Future<void> Function() accion, {String? exito}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await accion();
      if (exito != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(exito), behavior: SnackBarBehavior.floating));
      }
    } on ReglaNegocioException catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.mensaje), behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _cancelar(BuildContext context, Orden orden, ItemOrden item) async {
    final store = StoreScope.of(context);
    final motivo = await showDialog<String>(
      context: context,
      builder: (_) => _MotivoDialog(platillo: item.platillo.nombre),
    );
    if (motivo == null || !context.mounted) return;
    await _ejecutar(context, () => store.cancelarItem(orden.id, item.id, motivo), exito: 'Platillo cancelado');
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final orden = store.ordenPorId(ordenId);

    if (orden == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('La orden no existe')));
    }

    final abierta = orden.estado == EstadoOrden.abierta;
    final hayListos = orden.items.any((i) => i.estado == EstadoItem.listo);

    return Scaffold(
      appBar: AppBar(
        title: Text('Mesa ${orden.mesa}',
            style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(child: EtiquetaEstado(texto: orden.estado.etiqueta, color: orden.estado.color)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            'Orden #${orden.id} · ${orden.mesero.nombre} · ${orden.comensales} comensales · '
            'abierta a las ${hora(orden.creadaEn)} (${duracion(store.ahora.difference(orden.creadaEn))})',
            style: texto.bodySmall?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          for (final item in orden.items)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${item.cantidad} × ${item.platillo.nombre}',
                            style: texto.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: item.vigente ? null : TextDecoration.lineThrough,
                            )),
                        if (item.notas.isNotEmpty)
                          Text('“${item.notas}”',
                              style: texto.bodySmall?.copyWith(color: AppColors.muted, fontStyle: FontStyle.italic)),
                        if (item.motivoCancelacion != null)
                          Text('Motivo: ${item.motivoCancelacion}',
                              style: texto.bodySmall?.copyWith(color: AppColors.cancelado)),
                        const SizedBox(height: 2),
                        Text(pesos(item.vigente ? item.importe : item.precioUnitario * item.cantidad),
                            style: texto.bodyMedium?.copyWith(color: AppColors.dark)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      EtiquetaEstado(texto: item.estado.etiqueta, color: item.estado.color),
                      if (_puedeEditar && abierta && item.estado == EstadoItem.listo)
                        TextButton(
                          key: Key('entregar_${item.id}'),
                          onPressed: () => _ejecutar(
                            context,
                            () => store.cambiarEstadoItem(orden.id, item.id, EstadoItem.entregado),
                          ),
                          child: const Text('Entregar'),
                        ),
                      if (_puedeEditar && abierta && item.vigente && item.estado != EstadoItem.entregado)
                        TextButton(
                          key: Key('cancelar_${item.id}'),
                          style: TextButton.styleFrom(foregroundColor: AppColors.cancelado),
                          onPressed: () => _cancelar(context, orden, item),
                          child: const Text('Cancelar'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          const Divider(height: 28),
          _Fila('Subtotal', pesos(orden.subtotal)),
          if (orden.descuento > 0) _Fila('Descuento (${orden.descuentoPct.toStringAsFixed(0)}%)', '-${pesos(orden.descuento)}'),
          if (orden.propina > 0) _Fila('Propina', pesos(orden.propina)),
          _Fila('Total', pesos(orden.total), destacado: true, clave: const Key('total_orden')),
          if (orden.pagos.isNotEmpty) _Fila('Pagado', pesos(orden.pagado)),
          const SizedBox(height: 20),
          if (_puedeEditar && orden.activa) ...[
            if (abierta)
              OutlinedButton.icon(
                key: const Key('boton_agregar_platillos'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () {
                  final mesa = store.mesas.firstWhere((m) => m.numero == orden.mesa);
                  Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => TomarOrdenScreen(usuario: usuario, mesa: mesa),
                  ));
                },
                icon: const Icon(Icons.add),
                label: const Text('Agregar platillos'),
              ),
            if (abierta && hayListos) ...[
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                key: const Key('boton_entregar_listos'),
                onPressed: () => _ejecutar(context, () => store.entregarListos(orden.id),
                    exito: 'Platillos marcados como entregados'),
                icon: const Icon(Icons.room_service_outlined),
                label: const Text('Entregar todo lo listo'),
              ),
            ],
            if (abierta) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('boton_pedir_cuenta'),
                onPressed: () => _ejecutar(context, () => store.pedirCuenta(orden.id),
                    exito: 'Cuenta solicitada: caja ya la puede cobrar'),
                icon: const Icon(Icons.receipt_long),
                label: const Text('Pedir la cuenta'),
              ),
            ],
            if (orden.estado == EstadoOrden.porCobrar && orden.pagos.isEmpty)
              OutlinedButton.icon(
                key: const Key('boton_reabrir'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _ejecutar(context, () => store.reabrirOrden(orden.id),
                    exito: 'Orden reabierta'),
                icon: const Icon(Icons.undo),
                label: const Text('Reabrir orden'),
              ),
          ],
          if (!orden.activa)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: orden.estado.color.withAlpha(25),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text('Esta orden está ${orden.estado.etiqueta.toLowerCase()}.'),
            ),
        ],
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  final String titulo;
  final String valor;
  final bool destacado;
  final Key? clave;

  const _Fila(this.titulo, this.valor, {this.destacado = false, this.clave});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final estilo = destacado ? t.titleLarge?.copyWith(fontWeight: FontWeight.w800) : t.bodyLarge;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(titulo, style: estilo),
          const Spacer(),
          Text(valor, key: clave, style: estilo),
        ],
      ),
    );
  }
}

class _MotivoDialog extends StatefulWidget {
  final String platillo;

  const _MotivoDialog({required this.platillo});

  @override
  State<_MotivoDialog> createState() => _MotivoDialogState();
}

class _MotivoDialogState extends State<_MotivoDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Cancelar ${widget.platillo}'),
      content: TextField(
        key: const Key('campo_motivo'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(labelText: 'Motivo', hintText: 'Ej. El cliente se arrepintió'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Volver')),
        FilledButton(
          key: const Key('confirmar_cancelacion'),
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44), backgroundColor: AppColors.cancelado),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Cancelar platillo'),
        ),
      ],
    );
  }
}
