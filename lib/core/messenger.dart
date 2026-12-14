import 'package:material_ui/material_ui.dart';

/// Permite mostrar avisos (SnackBar) desde cualquier parte, incluso desde
/// acciones que no tienen un `BuildContext` a mano.
final appMessenger = GlobalKey<ScaffoldMessengerState>();

void showAppMessage(
  String text, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  appMessenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}
