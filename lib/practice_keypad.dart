import 'package:flutter/material.dart';

class PracticeKeypad extends StatelessWidget {
  const PracticeKeypad({
    super.key,
    required this.input,
    required this.locked,
    required this.onKey,
    this.maxKeySize = 76,
  });

  final String input;
  final double maxKeySize;
  final bool locked;
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = ((constraints.maxWidth - 16) / 3).clamp(48.0, maxKeySize);
        return Column(
          children: [
            for (final row in ['123', '456', '789', ' 0<'])
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final key in row.split(''))
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: SizedBox.square(
                        dimension: size,
                        child:
                            key == ' '
                                ? null
                                : Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Positioned.fill(
                                      child: Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color:
                                                colors.surfaceContainerHighest,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: TextButton(
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                          foregroundColor: colors.onSurface,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                          ),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed:
                                            locked ||
                                                    (key == '<'
                                                        ? input.isEmpty
                                                        : input.length >= 3)
                                                ? null
                                                : () => onKey(key),
                                        child:
                                            key == '<'
                                                ? const Icon(
                                                  Icons.backspace_outlined,
                                                  semanticLabel:
                                                      'Delete last digit',
                                                )
                                                : FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  child: Text(
                                                    key,
                                                    style:
                                                        Theme.of(context)
                                                            .textTheme
                                                            .headlineSmall,
                                                  ),
                                                ),
                                      ),
                                    ),
                                  ],
                                ),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}
