import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

/// Opens a Prism floating glass dialog above the app, matching settings and
/// every other alert, sheet and menu in the app.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  bool dismissible = true,
}) => prism.showFloatingDialog<T>(
  context: useRootNavigator
      ? Navigator.of(context, rootNavigator: true).context
      : context,
  dismissible: dismissible,
  child: Builder(builder: builder),
);
