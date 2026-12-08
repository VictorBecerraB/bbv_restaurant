import 'package:flutter/material.dart';

import '../models/menu.dart';
import '../models/mesa.dart';
import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/cantidad_stepper.dart';
import 'resumen_orden_screen.dart';

/// Pantalla 3 del diseño: menú por categorías, cantidades y notas por platillo.
/// Si la mesa ya tiene una orden abierta, lo que se elija se agrega a ella.
class TomarOrdenScreen extends StatefulWidget {
  final Usuario usuario;
  final Mesa mesa;

  const TomarOrdenScreen({super.key, required this.usuario, required this.mesa});

  @override
  State<TomarOrdenScreen> createState() => _TomarOrdenScreenState();
}

class _TomarOrdenScreenState extends State<TomarOrdenScreen> {
  static const int _maxPorPlatillo = 20;

  int _categoriaId = 1;
  String _busqueda = '';
  final Map<int, LineaPedido> _carrito = {};

  bool get _agregando => widget.mesa.ordenId != null;

  int get _piezas => _carrito.values.fold(0, (s, l) => s + l.cantidad);
  double get _subtotal => redondear(_carrito.values.fold(0.0, (s, l) => s + l.importe));

  void _cambiar(Platillo p, int delta) {
    final actual = _carrito[p.id];
    final nueva = (actual?.cantidad ?? 0) + delta;
    setState(() {
      if (nueva <= 0) {
        _carrito.remove(p.id);
      } else if (nueva <= _maxPorPlatillo) {
        _carrito[p.id] = actual?.copyWith(cantidad: nueva) ?? LineaPedido(platillo: p, cantidad: nueva);
      }
    });
  }

  Future<void> _editarNota(Platillo p) async {
    final actual = _carrito[p.id];
    if (actual == null) return;
    final nota = await showDialog<String>(
      context: context,
      builder: (_) => _NotaDialog(titulo: p.nombre, inicial: actual.notas),
    );
    if (nota != null) {
      setState(() => _carrito[p.id] = actual.copyWith(notas: nota.trim()));
    }
  }

  Future<void> _irAlResumen() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ResumenOrdenScreen(
        usuario: widget.usuario,
        mesa: widget.mesa,
        lineas: _carrito.values.toList(),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final q = _busqueda.trim().toLowerCase();
    final platillos = q.isEmpty
        ? store.platillosDe(_categoriaId)
        : store.menu.where((p) => p.nombre.toLowerCase().contains(q)).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mesa ${widget.mesa.numero}',
                style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(_agregando ? 'Agregar a la orden abierta' : 'Tomar orden',
                style: texto.bodySmall?.copyWith(color: AppColors.muted)),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: TextField(
              key: const Key('campo_busqueda'),
              onChanged: (v) => setState(() => _busqueda = v),
              decoration: const InputDecoration(
                hintText: 'Buscar platillo',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final c in store.categorias)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('categoria_${c.id}'),
                      avatar: Icon(c.icono, size: 18),
                      label: Text(c.nombre),
                      selected: _categoriaId == c.id,
                      onSelected: (_) => setState(() => _categoriaId = c.id),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              itemCount: platillos.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _PlatilloTile(
                platillo: platillos[i],
                linea: _carrito[platillos[i].id],
                onMas: () => _cambiar(platillos[i], 1),
                onMenos: () => _cambiar(platillos[i], -1),
                onNota: () => _editarNota(platillos[i]),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _carrito.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  key: const Key('boton_resumen'),
                  onPressed: _irAlResumen,
                  child: Text('Ver resumen · $_piezas platillos · ${pesos(_subtotal)}'),
                ),
              ),
            ),
    );
  }
}

class _PlatilloTile extends StatelessWidget {
  final Platillo platillo;
  final LineaPedido? linea;
  final VoidCallback onMas;
  final VoidCallback onMenos;
  final VoidCallback onNota;

  const _PlatilloTile({
    required this.platillo,
    required this.linea,
    required this.onMas,
    required this.onMenos,
    required this.onNota,
  });

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final cantidad = linea?.cantidad ?? 0;
    final agotado = !platillo.disponible;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cantidad > 0 ? AppColors.primary : AppColors.border, width: cantidad > 0 ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(platillo.nombre,
                        style: texto.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: agotado ? AppColors.muted : AppColors.dark,
                        )),
                    if (platillo.descripcion.isNotEmpty)
                      Text(platillo.descripcion, style: texto.bodySmall?.copyWith(color: AppColors.muted)),
                    const SizedBox(height: 4),
                    Text(pesos(platillo.precio),
                        style: texto.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: AppColors.primary)),
                  ],
                ),
              ),
              if (agotado)
                Chip(
                  label: const Text('Agotado'),
                  labelStyle: const TextStyle(color: AppColors.cancelado, fontWeight: FontWeight.w700),
                  backgroundColor: AppColors.cancelado.withAlpha(25),
                  side: BorderSide.none,
                )
              else
                CantidadStepper(
                  cantidad: cantidad,
                  onMas: onMas,
                  onMenos: cantidad > 0 ? onMenos : null,
                  masKey: Key('mas_${platillo.id}'),
                  menosKey: Key('menos_${platillo.id}'),
                ),
            ],
          ),
          if (cantidad > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                key: Key('nota_${platillo.id}'),
                onTap: onNota,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.edit_note, size: 20, color: AppColors.muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          (linea?.notas.isNotEmpty ?? false) ? linea!.notas : 'Agregar nota (sin cebolla, bien dorado…)',
                          style: texto.bodySmall?.copyWith(
                            color: (linea?.notas.isNotEmpty ?? false) ? AppColors.dark : AppColors.muted,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NotaDialog extends StatefulWidget {
  final String titulo;
  final String inicial;

  const _NotaDialog({required this.titulo, required this.inicial});

  @override
  State<_NotaDialog> createState() => _NotaDialogState();
}

class _NotaDialogState extends State<_NotaDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Nota · ${widget.titulo}'),
      content: TextField(
        key: const Key('campo_nota'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Ej. sin cebolla, bien dorado'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('guardar_nota'),
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
