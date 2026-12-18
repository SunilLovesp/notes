import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Something being dragged while organizing.
sealed class OrgItem {
  const OrgItem();
  String get label;
  String get emoji;
}

class FolderItem extends OrgItem {
  const FolderItem(this.folder);
  final Collection folder;
  @override
  String get label => folder.name;
  @override
  String get emoji => folder.emoji;
}

class NoteItem extends OrgItem {
  const NoteItem(this.note);
  final Note note;
  @override
  String get label => note.displayTitle;
  @override
  String get emoji => note.emoji ?? '📄';
}

/// Where an item would land relative to a row.
enum DropZone { before, into, after }

/// The item currently being dragged (null when idle), so drop banners can appear.
final organizeDrag = ValueNotifier<OrgItem?>(null);

/// Makes a row draggable with a long press. A long press released without moving opens [onMenu]
/// instead, so the same gesture still gives access to the row's actions.
class OrgDraggable extends StatefulWidget {
  const OrgDraggable({super.key, required this.item, required this.child, this.onMenu});

  final OrgItem item;
  final Widget child;
  final VoidCallback? onMenu;

  @override
  State<OrgDraggable> createState() => _OrgDraggableState();
}

class _OrgDraggableState extends State<OrgDraggable> {
  Offset _down = Offset.zero;

  void _autoScroll(Offset global) {
    final scrollable = Scrollable.maybeOf(context);
    final box = scrollable?.context.findRenderObject() as RenderBox?;
    if (scrollable == null || box == null) return;
    final pos = scrollable.position;
    final y = box.globalToLocal(global).dy;
    const edge = 90.0;
    double delta = 0;
    if (y < edge) delta = -(edge - y) / 4;
    if (y > box.size.height - edge - 60) delta = (y - (box.size.height - edge - 60)) / 4;
    if (delta != 0) pos.jumpTo((pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Listener(
      onPointerDown: (e) => _down = e.position,
      child: LongPressDraggable<OrgItem>(
        data: widget.item,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        hapticFeedbackOnStart: false,
        onDragStarted: () {
          Haptics.medium();
          organizeDrag.value = widget.item;
        },
        onDragUpdate: (d) => _autoScroll(d.globalPosition),
        onDragEnd: (_) => organizeDrag.value = null,
        onDraggableCanceled: (_, offset) {
          organizeDrag.value = null;
          if ((offset - _down).distance < 14) widget.onMenu?.call();
        },
        feedback: Transform.translate(
          offset: const Offset(-24, -28),
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 240),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(AppRadius.tile),
                border: Border.all(color: c.accent, width: 1.5),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 8)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.item.emoji, style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.headline.copyWith(color: c.ink, fontSize: 15),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: widget.child),
        child: widget.child,
      ),
    );
  }
}

/// A row that items can be dropped on: the middle drops [DropZone.into] (when [allowInto]),
/// the top and bottom edges drop before/after it.
class OrgDropTarget extends StatefulWidget {
  const OrgDropTarget({
    super.key,
    required this.child,
    required this.canAccept,
    required this.onDrop,
    this.allowInto = false,
    this.allowReorder = true,
  });

  final Widget child;
  final bool Function(OrgItem item, DropZone zone) canAccept;
  final void Function(OrgItem item, DropZone zone) onDrop;
  final bool allowInto;
  final bool allowReorder;

  @override
  State<OrgDropTarget> createState() => _OrgDropTargetState();
}

class _OrgDropTargetState extends State<OrgDropTarget> {
  DropZone? _zone;

  DropZone? _zoneFor(OrgItem item, Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final y = box.globalToLocal(global).dy / box.size.height;
    DropZone? z;
    if (widget.allowInto && (!widget.allowReorder || (y > 0.28 && y < 0.72))) {
      z = DropZone.into;
    } else if (widget.allowReorder) {
      z = y < 0.5 ? DropZone.before : DropZone.after;
    }
    return z != null && widget.canAccept(item, z) ? z : null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DragTarget<OrgItem>(
      // Only claim drops that can land here; releasing over the dragged row itself (or any row
      // that can't take it) cancels the drag, which opens the item's menu after a plain long press.
      onWillAcceptWithDetails: (d) => DropZone.values.any(
        (z) => (z == DropZone.into ? widget.allowInto : widget.allowReorder) && widget.canAccept(d.data, z),
      ),
      onMove: (d) {
        final z = _zoneFor(d.data, d.offset);
        if (z != _zone) {
          if (z != null) Haptics.selection();
          setState(() => _zone = z);
        }
      },
      onLeave: (_) => setState(() => _zone = null),
      onAcceptWithDetails: (d) {
        final z = _zone;
        setState(() => _zone = null);
        if (z != null) {
          Haptics.medium();
          widget.onDrop(d.data, z);
        }
      },
      builder: (context, _, _) => Stack(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              color: _zone == DropZone.into ? c.accentSoft : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.tile),
              border: Border.all(color: _zone == DropZone.into ? c.accent : Colors.transparent, width: 1.5),
            ),
            child: widget.child,
          ),
          if (_zone == DropZone.before || _zone == DropZone.after)
            Positioned(
              left: AppSpace.page,
              right: AppSpace.page,
              top: _zone == DropZone.before ? 0 : null,
              bottom: _zone == DropZone.after ? 0 : null,
              child: Container(
                height: 3,
                decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Appears while dragging: drop here to move the item up a level.
class OrgDropBanner extends StatelessWidget {
  const OrgDropBanner({super.key, required this.label, required this.canAccept, required this.onDrop});

  final String Function(OrgItem item) label;
  final bool Function(OrgItem item) canAccept;
  final void Function(OrgItem item) onDrop;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ValueListenableBuilder<OrgItem?>(
      valueListenable: organizeDrag,
      builder: (context, item, _) {
        final show = item != null && canAccept(item);
        return AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          child: !show
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, 4),
                  child: DragTarget<OrgItem>(
                    onWillAcceptWithDetails: (d) => canAccept(d.data),
                    onAcceptWithDetails: (d) {
                      Haptics.medium();
                      onDrop(d.data);
                    },
                    builder: (context, candidates, _) {
                      final hot = candidates.isNotEmpty;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
                        decoration: BoxDecoration(
                          color: hot ? c.accentSoft : c.fill,
                          borderRadius: BorderRadius.circular(AppRadius.tile),
                          border: Border.all(color: hot ? c.accent : c.cardBorder, width: 1.5),
                        ),
                        child: Row(
                          children: [
                            Icon(CupertinoIcons.arrow_turn_left_up, size: 18, color: hot ? c.accent : c.inkSecondary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                label(item),
                                style: AppType.subhead.copyWith(
                                  color: hot ? c.accent : c.inkSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        );
      },
    );
  }
}
