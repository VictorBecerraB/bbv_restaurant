import 'package:flutter/widgets.dart';

import 'orden_store.dart';

/// Pone el [OrdenStore] al alcance de todas las pantallas. Las pantallas que
/// llaman a `StoreScope.of(context)` se reconstruyen solas cuando cambia el store.
class StoreScope extends InheritedNotifier<OrdenStore> {
  StoreScope({super.key, required OrdenStore store, required Widget child})
      : super(notifier: store, child: child);

  static OrdenStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<StoreScope>();
    assert(scope != null, 'Falta un StoreScope arriba en el árbol de widgets');
    return scope!.notifier!;
  }
}
