import 'package:flutter/material.dart';

import '../models/mesa.dart';
import '../models/usuario.dart';
import '../services/store_scope.dart';
import '../theme/app_theme.dart';
import '../widgets/mesa_card.dart';
import '../widgets/stat_card.dart';
import 'caja_tab.dart';
import 'cocina_tab.dart';
import 'login_screen.dart';
import 'menu_admin_screen.dart';
import 'notificaciones_screen.dart';
import 'orden_detalle_screen.dart';
import 'ordenes_tab.dart';
import 'tomar_orden_screen.dart';

/// Pantalla inicial. Muestra las pestañas que corresponden al rol del usuario
/// (mesas y órdenes, cocina, caja o perfil).
class HomeScreen extends StatefulWidget {
  static const routeName = '/home';

  final Usuario usuario;

  const HomeScreen({super.key, required this.usuario});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// Pestañas de la barra inferior.
enum _Seccion { mesas, ordenes, cocina, caja, perfil }

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  String? _zona; // null = todas

  void _aviso(String mensaje) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(mensaje), behavior: SnackBarBehavior.floating));
  }

  void _tomarOrden(Mesa mesa) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => TomarOrdenScreen(usuario: widget.usuario, mesa: mesa),
    ));
  }

  void _verOrden(Mesa mesa) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => OrdenDetalleScreen(usuario: widget.usuario, ordenId: mesa.ordenId!),
    ));
  }

  /// Botón "Nueva orden": elige una mesa libre y abre el menú.
  void _nuevaOrden() {
    final libres = StoreScope.of(context).mesas.where((m) => m.estado == EstadoMesa.libre).toList();
    if (libres.isEmpty) {
      _aviso('No hay mesas libres');
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('¿Para qué mesa es la orden?',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in libres)
                  ActionChip(
                    key: Key('elegir_mesa_${m.numero}'),
                    label: Text('Mesa ${m.numero} · ${m.zona}'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _tomarOrden(m);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cerrarSesion() async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Seguro que quieres salir?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );
    if (confirmar == true && mounted) {
      StoreScope.of(context).cerrarSesion();
      Navigator.of(context).pushReplacementNamed(LoginScreen.routeName);
    }
  }

  void _verMesa(Mesa mesa) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) {
        final texto = Theme.of(ctx).textTheme;
        final libre = mesa.estado == EstadoMesa.libre;
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('Mesa ${mesa.numero}',
                      style: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(width: 12),
                  Chip(
                    label: Text(mesa.estado.etiqueta),
                    labelStyle: TextStyle(color: mesa.estado.color, fontWeight: FontWeight.w700),
                    backgroundColor: mesa.estado.color.withAlpha(30),
                    side: BorderSide.none,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _Dato(icono: Icons.place_outlined, texto: 'Zona: ${mesa.zona}'),
              _Dato(icono: Icons.event_seat_outlined, texto: '${mesa.asientos} lugares'),
              if (!libre) ...[
                _Dato(icono: Icons.people_outline, texto: '${mesa.comensales} comensales'),
                _Dato(icono: Icons.timer_outlined, texto: '${mesa.minutos} min desde que se abrió'),
                _Dato(icono: Icons.badge_outlined, texto: 'Atiende: ${mesa.mesero}'),
                _Dato(
                  icono: Icons.payments_outlined,
                  texto: 'Cuenta: \$${mesa.total!.toStringAsFixed(2)}',
                ),
              ],
              const SizedBox(height: 20),
              if (!libre || _puedeTomarOrden)
              FilledButton.icon(
                key: const Key('boton_mesa_accion'),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (libre) {
                    _tomarOrden(mesa);
                  } else {
                    _verOrden(mesa);
                  }
                },
                icon: Icon(libre ? Icons.add : Icons.receipt_long),
                label: Text(libre ? 'Abrir mesa y tomar orden' : 'Ver orden'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.usuario;
    final texto = Theme.of(context).textTheme;
    final store = StoreScope.of(context);
    final noLeidas = store.noLeidas(u);
    final errorConexion = store.errorConexion;
    final secciones = _secciones;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(
          children: [
            CircleAvatar(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              child: Text(u.iniciales, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hola, ${u.nombre.split(' ').first}',
                    style: texto.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text('${u.rol.etiqueta} · Tacos Brothers',
                    style: texto.bodySmall?.copyWith(color: AppColors.muted)),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('boton_notificaciones'),
            tooltip: 'Notificaciones',
            onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => NotificacionesScreen(usuario: u),
            )),
            icon: Badge(
              isLabelVisible: noLeidas > 0,
              label: Text('$noLeidas'),
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Cerrar sesión',
            onPressed: _cerrarSesion,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (errorConexion != null)
            Container(
              key: const Key('aviso_sin_conexion'),
              width: double.infinity,
              color: const Color(0xFFFFE3E3),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off, color: Color(0xFFC92A2A), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Sin conexión con el servidor: $errorConexion',
                        style: const TextStyle(color: Color(0xFFC92A2A))),
                  ),
                ],
              ),
            ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                for (final seccion in secciones) _contenido(seccion, texto),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: secciones[_tab] == _Seccion.mesas && _puedeTomarOrden
          ? FloatingActionButton.extended(
              key: const Key('boton_nueva_orden'),
              onPressed: _nuevaOrden,
              icon: const Icon(Icons.add),
              label: const Text('Nueva orden'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          for (final seccion in secciones) _destino(seccion),
        ],
      ),
    );
  }

  /// Pestañas según el rol: cada quien ve solo lo que necesita.
  List<_Seccion> get _secciones {
    switch (widget.usuario.rol) {
      case Rol.mesero:
        return const [_Seccion.mesas, _Seccion.ordenes, _Seccion.perfil];
      case Rol.cocinero:
        return const [_Seccion.cocina, _Seccion.perfil];
      case Rol.cajero:
        return const [_Seccion.caja, _Seccion.mesas, _Seccion.perfil];
      case Rol.gerente:
        return const [_Seccion.mesas, _Seccion.ordenes, _Seccion.cocina, _Seccion.caja, _Seccion.perfil];
    }
  }

  bool get _puedeTomarOrden => widget.usuario.rol == Rol.mesero || widget.usuario.rol == Rol.gerente;

  Widget _contenido(_Seccion seccion, TextTheme texto) {
    switch (seccion) {
      case _Seccion.mesas:
        return _buildMesas(texto);
      case _Seccion.ordenes:
        return OrdenesTab(usuario: widget.usuario);
      case _Seccion.cocina:
        return const CocinaTab();
      case _Seccion.caja:
        return CajaTab(usuario: widget.usuario);
      case _Seccion.perfil:
        return _buildPerfil(texto);
    }
  }

  NavigationDestination _destino(_Seccion seccion) {
    switch (seccion) {
      case _Seccion.mesas:
        return const NavigationDestination(icon: Icon(Icons.table_restaurant_outlined), selectedIcon: Icon(Icons.table_restaurant), label: 'Mesas');
      case _Seccion.ordenes:
        return const NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Órdenes');
      case _Seccion.cocina:
        return const NavigationDestination(icon: Icon(Icons.soup_kitchen_outlined), selectedIcon: Icon(Icons.soup_kitchen), label: 'Cocina');
      case _Seccion.caja:
        return const NavigationDestination(icon: Icon(Icons.point_of_sale_outlined), selectedIcon: Icon(Icons.point_of_sale), label: 'Caja');
      case _Seccion.perfil:
        return const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Perfil');
    }
  }

  Widget _buildMesas(TextTheme texto) {
    final todas = StoreScope.of(context).mesas;
    final mesas = _zona == null ? todas : todas.where((m) => m.zona == _zona).toList();
    int contar(EstadoMesa estado) => todas.where((m) => m.estado == estado).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      children: [
        Row(
          children: [
            StatCard(titulo: 'Libres', valor: contar(EstadoMesa.libre), color: AppColors.libre, icono: Icons.check_circle_outline),
            const SizedBox(width: 10),
            StatCard(titulo: 'Ocupadas', valor: contar(EstadoMesa.ocupada), color: AppColors.ocupada, icono: Icons.restaurant),
            const SizedBox(width: 10),
            StatCard(titulo: 'Por cobrar', valor: contar(EstadoMesa.porCobrar), color: AppColors.porCobrar, icono: Icons.payments_outlined),
          ],
        ),
        const SizedBox(height: 24),
        Text('Mesas', style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Todas'),
              selected: _zona == null,
              onSelected: (_) => setState(() => _zona = null),
            ),
            for (final z in StoreScope.of(context).zonas)
              ChoiceChip(
                label: Text(z),
                selected: _zona == z,
                onSelected: (_) => setState(() => _zona = z),
              ),
          ],
        ),
        const SizedBox(height: 16),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: mesas.length,
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 180,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.82,
          ),
          itemBuilder: (_, i) {
            final mesa = mesas[i];
            return MesaCard(mesa: mesa, onTap: () => _verMesa(mesa));
          },
        ),
      ],
    );
  }

  Widget _buildPerfil(TextTheme texto) {
    final u = widget.usuario;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 16),
        Center(
          child: CircleAvatar(
            radius: 44,
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            child: Text(u.iniciales, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 16),
        Text(u.nombre, textAlign: TextAlign.center, style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        Text('@${u.usuario} · ${u.rol.etiqueta}',
            textAlign: TextAlign.center, style: texto.bodyMedium?.copyWith(color: AppColors.muted)),
        const SizedBox(height: 32),
        if (u.rol == Rol.gerente) ...[
          OutlinedButton.icon(
            key: const Key('boton_menu_admin'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const MenuAdminScreen()),
            ),
            icon: const Icon(Icons.restaurant_menu),
            label: const Text('Disponibilidad del menú'),
          ),
          const SizedBox(height: 12),
        ],
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _cerrarSesion,
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
        ),
      ],
    );
  }
}

class _Dato extends StatelessWidget {
  final IconData icono;
  final String texto;

  const _Dato({required this.icono, required this.texto});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icono, size: 20, color: AppColors.muted),
          const SizedBox(width: 10),
          Text(texto),
        ],
      ),
    );
  }
}
