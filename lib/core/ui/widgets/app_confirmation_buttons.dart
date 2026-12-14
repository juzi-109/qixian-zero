import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

class AppConfirmationButtons extends StatelessWidget {
  const AppConfirmationButtons({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    required this.confirmChild,
  });

  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;
  final Widget confirmChild;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Expanded(
        child: prism.OutlinedButton(
          onPressed: onCancel,
          child: const Text('取消'),
        ),
      ),
      Expanded(
        flex: 2,
        child: prism.FilledButton(
          onPressed: onConfirm,
          child: confirmChild,
        ),
      ),
    ],
  );
}
