import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Tickets of different heights in columns, without holes. Each one goes under
/// the shortest column, so none starts higher than an older one.
class TicketWall extends StatelessWidget {
  const TicketWall({
    super.key,
    required this.columns,
    required this.gap,
    required this.children,
  });

  final int columns;
  final double gap;

  /// Oldest first.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _Wall(
    columns: columns,
    gap: gap,
    children: [
      for (final child in children)
        // The keyboard and screen readers finish a ticket before the next one.
        FocusTraversalGroup(
          key: child.key,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            child: child,
          ),
        ),
    ],
  );
}

class _Wall extends MultiChildRenderObjectWidget {
  const _Wall({required this.columns, required this.gap, super.children});

  final int columns;
  final double gap;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWall(columns, gap);

  @override
  void updateRenderObject(BuildContext context, _RenderWall renderObject) =>
      renderObject.update(columns, gap);
}

class _WallData extends ContainerBoxParentData<RenderBox> {}

class _RenderWall extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WallData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WallData> {
  _RenderWall(this._columns, this._gap);

  int _columns;
  double _gap;

  void update(int columns, double gap) {
    if (columns == _columns && gap == _gap) return;
    _columns = columns;
    _gap = gap;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WallData) child.parentData = _WallData();
  }

  @override
  void performLayout() {
    final width = (constraints.maxWidth - _gap * (_columns - 1)) / _columns;
    final bottoms = List.filled(_columns, 0.0);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      final top = bottoms.reduce(math.min);
      final column = bottoms.indexOf(top);
      (child.parentData! as _WallData).offset = Offset(
        column * (width + _gap),
        top,
      );
      bottoms[column] = top + child.size.height + _gap;
    }
    size = constraints.constrain(
      Size(constraints.maxWidth, bottoms.reduce(math.max)),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
