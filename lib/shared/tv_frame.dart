import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Marco de toda la app en la TV: deja margen en los bordes, dibuja un borde
/// alrededor de lo seleccionado con el control remoto (en cualquier pantalla)
/// y evita que las flechas se queden trabadas en una caja de texto.
class TvFrame extends StatefulWidget {
  const TvFrame({super.key, required this.child});
  final Widget child;

  /// Margen de seguridad: algunas TV recortan los bordes de la imagen.
  static const margin = EdgeInsets.symmetric(horizontal: 24, vertical: 16);

  @override
  State<TvFrame> createState() => _TvFrameState();
}

class _TvFrameState extends State<TvFrame> {
  final _area = GlobalKey();
  final _ring = ValueNotifier<Rect?>(null);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocus);
    WidgetsBinding.instance.addPostFrameCallback(_follow);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocus);
    _ring.dispose();
    super.dispose();
  }

  void _onFocus() => WidgetsBinding.instance.scheduleFrame();

  /// Después de cada cuadro que se dibuja (no pide cuadros de más) vuelve a
  /// medir lo seleccionado: así el borde lo sigue al desplazar una lista.
  void _follow(Duration _) {
    if (!mounted) return;
    _ring.value = _focusedRect();
    WidgetsBinding.instance.addPostFrameCallback(_follow);
  }

  Rect? _focusedRect() {
    final node = FocusManager.instance.primaryFocus;
    final area = _area.currentContext?.findRenderObject();
    if (node == null || node is FocusScopeNode || area is! RenderBox) {
      return null;
    }
    final box = node.context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(area),
      Offset.zero & box.size,
    );
    // Algo casi del tamaño de la pantalla no es un botón.
    if (rect.width > area.size.width * 0.95 &&
        rect.height > area.size.height * 0.8) {
      return null;
    }
    return rect;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus;
    final field = focus?.context?.findAncestorStateOfType<EditableTextState>();
    if (focus == null || field == null) return KeyEventResult.ignored;
    // En una caja de texto, arriba y abajo salen de ella (Flutter los usa
    // para mover el cursor) y OK vuelve a abrir el teclado.
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        focus.focusInDirection(TraversalDirection.up);
      case LogicalKeyboardKey.arrowDown:
        focus.focusInDirection(TraversalDirection.down);
      case LogicalKeyboardKey.select:
        field.requestKeyboard();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding + TvFrame.margin,
        viewPadding: media.viewPadding + TvFrame.margin,
      ),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: Stack(
          key: _area,
          fit: StackFit.expand,
          children: [
            widget.child,
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('tv-seleccion'),
                  painter: _RingPainter(
                    _ring,
                    Theme.of(context).colorScheme.onSurface,
                    Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.rect, this.color, this.outline) : super(repaint: rect);
  final ValueNotifier<Rect?> rect;
  final Color color;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect.value;
    if (r == null) return;
    final box = r.inflate(3);
    // Botones cuadrados: círculo. Lo demás: esquinas suaves.
    final round = (r.width - r.height).abs() < 4 && r.width < 90;
    final shape = RRect.fromRectAndRadius(
      box,
      Radius.circular(round ? box.shortestSide / 2 : 16),
    );
    final paint = Paint()..style = PaintingStyle.stroke;
    // Un filo del color del fondo, para que se vea sobre cualquier portada.
    canvas
      ..drawRRect(
        shape,
        paint
          ..color = outline
          ..strokeWidth = 6,
      )
      ..drawRRect(
        shape,
        paint
          ..color = color
          ..strokeWidth = 3,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.outline != outline || old.rect != rect;
}

/// Barra lateral + contenido en la TV. Cada pestaña tiene su propio
/// navegador y las flechas de Flutter no salen de él: aquí, izquierda en el
/// borde del contenido pasa a la barra y derecha en la barra, al contenido.
class TvShell extends StatefulWidget {
  const TvShell({
    super.key,
    required this.sidebar,
    required this.content,
    required this.navigator,
  });
  final Widget sidebar;
  final Widget content;

  /// El navegador de la pestaña abierta.
  final NavigatorState? Function() navigator;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  final _sidebar = FocusScopeNode(debugLabel: 'Barra lateral TV');
  static final _order = ReadingOrderTraversalPolicy();

  @override
  void initState() {
    super.initState();
    // El control remoto empieza en la barra.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter(_sidebar);
    });
  }

  @override
  void dispose() {
    _sidebar.dispose();
    super.dispose();
  }

  /// Selecciona lo último que estaba seleccionado en [scope], o lo primero.
  void _enter(FocusScopeNode scope) {
    final last = scope.focusedChild;
    if (last != null && last is! FocusScopeNode && last.canRequestFocus) {
      last.requestFocus();
    } else {
      _order.findFirstFocus(scope)?.requestFocus();
    }
  }

  KeyEventResult _fromContent(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null ||
        focus.context?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored; // Mueve el cursor del texto.
    }
    if (focus is FocusScopeNode ||
        !focus.focusInDirection(TraversalDirection.left)) {
      _enter(_sidebar);
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _fromSidebar(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    // La pantalla de arriba del navegador: las tapadas no aceptan selección.
    final scope = widget
        .navigator()
        ?.focusNode
        .descendants
        .whereType<FocusScopeNode>()
        .where((s) => s.canRequestFocus)
        .lastOrNull;
    if (scope != null) _enter(scope);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      FocusScope(
        node: _sidebar,
        onKeyEvent: _fromSidebar,
        child: widget.sidebar,
      ),
      Expanded(
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _fromContent,
          child: widget.content,
        ),
      ),
    ],
  );
}
