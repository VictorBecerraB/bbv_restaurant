import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Control "− 2 +" para cambiar la cantidad de un platillo.
class CantidadStepper extends StatelessWidget {
  final int cantidad;
  final VoidCallback? onMas;
  final VoidCallback? onMenos;
  final Key? masKey;
  final Key? menosKey;

  const CantidadStepper({
    super.key,
    required this.cantidad,
    required this.onMas,
    required this.onMenos,
    this.masKey,
    this.menosKey,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          key: menosKey,
          tooltip: 'Quitar uno',
          onPressed: onMenos,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 36,
          child: Text(
            '$cantidad',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: cantidad > 0 ? AppColors.primary : AppColors.muted,
                ),
          ),
        ),
        IconButton.filled(
          key: masKey,
          tooltip: 'Agregar uno',
          onPressed: onMas,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}
