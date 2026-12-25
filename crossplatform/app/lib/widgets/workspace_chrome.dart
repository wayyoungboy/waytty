import 'package:flutter/material.dart';
import 'package:waytty_l10n/waytty_l10n.dart';

const workspaceGreen = Color(0xFF87BB87);
const workspaceSurface = Color(0xFF151515);
const workspaceDivider = BorderSide(color: Color(0xFF323232));

class WorkspaceButton extends StatelessWidget {
  const WorkspaceButton(
    this.icon,
    this.title,
    this.action, {
    super.key,
    this.selected = false,
    this.size = 16,
    this.extent = 26,
  });
  final IconData icon;
  final String title;
  final VoidCallback? action;
  final bool selected;
  final double size, extent;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: extent,
    child: IconButton(
      tooltip: tr(context, title),
      onPressed: action,
      isSelected: selected,
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        backgroundColor: selected
            ? const Color(0xFF202720)
            : Colors.transparent,
        foregroundColor: selected ? workspaceGreen : const Color(0xFFCDCDCD),
      ),
      icon: Icon(icon, size: size),
    ),
  );
}

class WorkspaceHeader extends StatelessWidget {
  const WorkspaceHeader(
    this.title, {
    super.key,
    this.close,
    this.closeTitle,
    this.actions = const [],
    this.trailing = const [],
  });
  final String title;
  final VoidCallback? close;
  final String? closeTitle;
  final List<Widget> actions, trailing;

  @override
  Widget build(BuildContext context) => Container(
    height: 30,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: const BoxDecoration(
      color: Color(0xFF101010),
      border: Border(bottom: workspaceDivider),
    ),
    child: Row(
      children: [
        Container(
          height: 22,
          padding: EdgeInsets.only(left: 8, right: close == null ? 8 : 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xFF619161)),
            color: const Color(0xFF131913),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              LText(
                title,
                style: const TextStyle(color: workspaceGreen, fontSize: 12),
              ),
              if (close != null) ...[
                const SizedBox(width: 6),
                WorkspaceButton(
                  Icons.close,
                  closeTitle!,
                  close,
                  size: 13,
                  extent: 20,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: actions),
          ),
        ),
        ...trailing,
      ],
    ),
  );
}

class WorkspaceDividerHandle extends StatelessWidget {
  const WorkspaceDividerHandle({super.key, required this.onDrag});
  final ValueChanged<double> onDrag;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (event) => onDrag(event.delta.dx),
      child: const SizedBox(
        width: 5,
        child: Center(
          child: VerticalDivider(
            width: 1,
            thickness: 1,
            color: Color(0xFF383838),
          ),
        ),
      ),
    ),
  );
}
