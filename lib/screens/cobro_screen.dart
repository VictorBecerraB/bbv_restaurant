import 'package:flutter/material.dart';

import '../models/orden.dart';
import '../models/usuario.dart';
import '../services/orden_store.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../utils/formato.dart';
import '../widgets/cantidad_stepper.dart';

/// Pantalla 6 del diseño: cobro de una cuenta. Descuento, propina, división
/// de la cuenta, forma de pago, cambio y ticket.
class CobroScreen extends StatefulWidget {
  final Usuario usuario;
  final int ordenId;

  const CobroScreen({super.key, required this.usuario, required this.ordenId});

  @override
  State<CobroScreen> createState() => _CobroScreenState();
}

class _CobroScreenState extends State<CobroScreen> {
  static const List<double> _descuentos = [0, 5, 10, 15, 20];
  static const List<int> _propinas = [0, 10, 15, 20];

  final TextEditingController _recibido = TextEditingController();
  double _descPct = 0;
  int _propPct = 0; // -1 = monto libre
  double _propinaOtra = 0;
  int _restantes = 1; // personas que faltan por pagar
  MetodoPago _metodo = MetodoPago.efectivo;
  bool _iniciado = false;
  bool _cobrando = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_iniciado) return;
    _iniciado = true;
    final orden = StoreScope.of(context).ordenPorId(widget.ordenId);
    if (orden != null) {
      _descPct = orden.descuentoPct;
      if (orden.propina > 0) {
        _propPct = -1;
        _propinaOtra = orden.propina;
      }
    }
  }

  @override
  void dispose() {
    _recibido.dispose();
    super.dispose();
  }

  void _aviso(String mensaje) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje), behavior: SnackBarBehavior.floating));
  }

  Future<void> _aplicarAjustes(Orden orden) async {
    final base = orden.subtotal - orden.subtotal * _descPct / 100;
    final propina = _propPct == -1 ? _propinaOtra : redondear(base * _propPct / 100);
    try {
      await StoreScope.of(context).aplicarAjustes(orden.id, descuentoPct: _descPct, propina: propina);
    } on ReglaNegocioException catch (e) {
      _aviso(e.mensaje);
    }
  }

  Future<void> _propinaLibre(Orden orden) async {
    final monto = await showDialog<double>(
      context: context,
      builder: (_) => _MontoDialog(inicial: _propinaOtra),
    );
    if (monto == null) return;
    setState(() {
      _propPct = -1;
      _propinaOtra = monto;
    });
    await _aplicarAjustes(orden);
  }

  double _montoActual(Orden orden) =>
      _restantes <= 1 ? orden.saldo : redondear(orden.saldo / _restantes);

  double? get _recibidoNum => double.tryParse(_recibido.text.trim().replaceAll(',', '.'));

  Future<void> _cobrar(Orden orden) async {
    final store = StoreScope.of(context);
    final navegador = Navigator.of(context);
    final monto = _montoActual(orden);
    final recibido = _recibidoNum;
    Pago pago;
    setState(() => _cobrando = true);
    try {
      pago = await store.registrarPago(
        orden.id,
        metodo: _metodo,
        monto: monto,
        cajeroId: widget.usuario.id,
        recibido: _metodo == MetodoPago.efectivo ? recibido : null,
      );
    } on ReglaNegocioException catch (e) {
      if (mounted) setState(() => _cobrando = false);
      _aviso(e.mensaje);
      return;
    }
    // En modo API la orden se reemplaza por la que regresó el servidor.
    final actual = store.ordenPorId(orden.id) ?? orden;
    _recibido.clear();
    if (_restantes > 1) _restantes--;
    if (!mounted) return;
    setState(() => _cobrando = false);

    if (actual.estado == EstadoOrden.pagada) {
      await showDialog<void>(context: context, builder: (_) => _TicketDialog(orden: actual));
      navegador.pop();
    } else {
      final cambio = pago.cambio ?? 0;
      final textoCambio = cambio > 0 ? ' · Cambio ${pesos(cambio)}' : '';
      _aviso('Pago registrado (${pesos(pago.monto)}). Faltan ${pesos(actual.saldo)}$textoCambio');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final texto = Theme.of(context).textTheme;
    final orden = store.ordenPorId(widget.ordenId);

    if (orden == null || orden.estado != EstadoOrden.porCobrar) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Esta cuenta ya no está por cobrar')),
      );
    }

    final bloqueado = orden.pagos.isNotEmpty;
    final monto = _montoActual(orden);
    final recibido = _recibidoNum;
    final efectivo = _metodo == MetodoPago.efectivo;
    final puedeCobrar = !efectivo || (recibido != null && recibido + 0.005 >= monto);

    return Scaffold(
      appBar: AppBar(
        title: Text('Cobrar · Mesa ${orden.mesa}',
            style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (final i in orden.itemsVigentes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(child: Text('${i.cantidad} × ${i.platillo.nombre}')),
                        Text(pesos(i.importe)),
                      ],
                    ),
                  ),
                const Divider(height: 20),
                _Fila('Subtotal', pesos(orden.subtotal)),
                if (orden.descuento > 0)
                  _Fila('Descuento (${orden.descuentoPct.toStringAsFixed(0)}%)', '-${pesos(orden.descuento)}'),
                if (orden.propina > 0) _Fila('Propina', pesos(orden.propina)),
                _Fila('Total', pesos(orden.total), destacado: true, clave: const Key('total_cobro')),
                if (bloqueado) _Fila('Pagado', pesos(orden.pagado)),
                if (bloqueado) _Fila('Saldo', pesos(orden.saldo), clave: const Key('saldo_cobro')),
              ],
            ),
          ),
          _Seccion('Descuento', bloqueado ? 'No se puede cambiar después del primer pago' : null),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in _descuentos)
                ChoiceChip(
                  key: Key('descuento_${d.toInt()}'),
                  label: Text(d == 0 ? 'Sin descuento' : '${d.toInt()}%'),
                  selected: _descPct == d,
                  onSelected: bloqueado
                      ? null
                      : (_) {
                          setState(() => _descPct = d);
                          _aplicarAjustes(orden);
                        },
                ),
            ],
          ),
          const _Seccion('Propina', null),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _propinas)
                ChoiceChip(
                  key: Key('propina_$p'),
                  label: Text(p == 0 ? 'Sin propina' : '$p%'),
                  selected: _propPct == p,
                  onSelected: bloqueado
                      ? null
                      : (_) {
                          setState(() => _propPct = p);
                          _aplicarAjustes(orden);
                        },
                ),
              ChoiceChip(
                key: const Key('propina_otra'),
                label: Text(_propPct == -1 ? 'Otra: ${pesos(_propinaOtra)}' : 'Otra'),
                selected: _propPct == -1,
                onSelected: bloqueado ? null : (_) => _propinaLibre(orden),
              ),
            ],
          ),
          const _Seccion('Dividir cuenta', 'Cada persona paga una parte; la última cubre el resto'),
          Row(
            children: [
              const Expanded(child: Text('Personas que pagan')),
              CantidadStepper(
                cantidad: _restantes,
                onMenos: _restantes > 1 ? () => setState(() => _restantes--) : null,
                onMas: _restantes < 12 ? () => setState(() => _restantes++) : null,
                masKey: const Key('personas_mas'),
                menosKey: const Key('personas_menos'),
              ),
            ],
          ),
          const _Seccion('Forma de pago', null),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in MetodoPago.values)
                ChoiceChip(
                  key: Key('metodo_${m.name}'),
                  avatar: Icon(m.icono, size: 18),
                  label: Text(m.etiqueta),
                  selected: _metodo == m,
                  onSelected: (_) => setState(() => _metodo = m),
                ),
            ],
          ),
          if (efectivo) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('campo_recibido'),
                    controller: _recibido,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(labelText: 'Efectivo recibido', prefixText: '\$ '),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  key: const Key('boton_exacto'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(88, 56)),
                  onPressed: () => setState(() => _recibido.text = monto.toStringAsFixed(2)),
                  child: const Text('Exacto'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (recibido != null)
              Text(
                recibido + 0.005 >= monto
                    ? 'Cambio: ${pesos(redondear(recibido - monto))}'
                    : 'Faltan ${pesos(redondear(monto - recibido))}',
                key: const Key('texto_cambio'),
                style: texto.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: recibido + 0.005 >= monto ? AppColors.libre : AppColors.cancelado,
                ),
              ),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('boton_cobrar'),
            onPressed: puedeCobrar && !_cobrando ? () => _cobrar(orden) : null,
            icon: const Icon(Icons.payments),
            label: Text(_restantes > 1 ? 'Cobrar ${pesos(monto)} (1 de $_restantes)' : 'Cobrar ${pesos(monto)}'),
          ),
        ],
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  final String titulo;
  final String? ayuda;

  const _Seccion(this.titulo, this.ayuda);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          if (ayuda != null) Text(ayuda!, style: t.bodySmall?.copyWith(color: AppColors.muted)),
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
    final estilo = destacado ? t.titleLarge?.copyWith(fontWeight: FontWeight.w800) : t.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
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

class _MontoDialog extends StatefulWidget {
  final double inicial;

  const _MontoDialog({required this.inicial});

  @override
  State<_MontoDialog> createState() => _MontoDialogState();
}

class _MontoDialogState extends State<_MontoDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.inicial > 0 ? widget.inicial.toStringAsFixed(2) : '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Propina'),
      content: TextField(
        key: const Key('campo_propina'),
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Monto', prefixText: '\$ '),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          key: const Key('guardar_propina'),
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
          onPressed: () {
            final v = double.tryParse(_controller.text.trim().replaceAll(',', '.'));
            Navigator.pop(context, (v == null || v < 0) ? 0.0 : v);
          },
          child: const Text('Aplicar'),
        ),
      ],
    );
  }
}

/// Ticket de la cuenta cerrada. La impresión en la térmica ESC/POS se
/// conecta en la fase de integración con el hardware; aquí se simula.
class _TicketDialog extends StatelessWidget {
  final Orden orden;

  const _TicketDialog({required this.orden});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cambio = orden.pagos.fold<double>(0, (s, p) => s + (p.cambio ?? 0));

    return AlertDialog(
      title: Text('Ticket · Mesa ${orden.mesa}'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Tacos Brothers · Orden #${orden.id}', style: t.bodySmall?.copyWith(color: AppColors.muted)),
            Text('${hora(orden.cerradaEn ?? orden.creadaEn)} · Atendió ${orden.mesero.nombre.split(' ').first}',
                style: t.bodySmall?.copyWith(color: AppColors.muted)),
            const Divider(),
            for (final i in orden.itemsVigentes)
              Row(
                children: [
                  Expanded(child: Text('${i.cantidad} × ${i.platillo.nombre}')),
                  Text(pesos(i.importe)),
                ],
              ),
            const Divider(),
            _Fila('Subtotal', pesos(orden.subtotal)),
            if (orden.descuento > 0) _Fila('Descuento', '-${pesos(orden.descuento)}'),
            if (orden.propina > 0) _Fila('Propina', pesos(orden.propina)),
            _Fila('Total', pesos(orden.total), destacado: true),
            const Divider(),
            for (final p in orden.pagos) _Fila(p.metodo.etiqueta, pesos(p.monto)),
            if (cambio > 0) _Fila('Cambio', pesos(cambio)),
            const SizedBox(height: 8),
            const Center(child: Text('¡Gracias por su visita!')),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('imprimir_ticket'),
          onPressed: () => ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(
              content: Text('Ticket enviado a la impresora (simulado)'),
              behavior: SnackBarBehavior.floating,
            )),
          child: const Text('Imprimir'),
        ),
        FilledButton(
          key: const Key('cerrar_ticket'),
          style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
          onPressed: () => Navigator.pop(context),
          child: const Text('Listo'),
        ),
      ],
    );
  }
}
