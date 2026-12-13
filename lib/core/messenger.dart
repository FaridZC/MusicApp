import 'package:material_ui/material_ui.dart';

/// Permite mostrar avisos (SnackBar) desde cualquier parte, incluso desde
/// acciones que no tienen un `BuildContext` a mano.
final appMessenger = GlobalKey<ScaffoldMessengerState>();

void showAppMessage(String text) {
  appMessenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
