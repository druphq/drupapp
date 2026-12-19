import 'package:flutter/material.dart';

import '../../theme/app_style.dart';
import '../../utils/extension.dart';

/// Vehicle years the server accepts: 2000 up to next year.
const int kFirstVehicleYear = 2000;
int lastVehicleYear() => DateTime.now().year + 1;

/// Opens a sheet listing years, newest first, with [selected] ticked and
/// scrolled into view. Returns the picked year, or null when dismissed.
Future<int?> showYearPickerSheet(
  BuildContext context, {
  int? selected,
  String title = 'Vehicle year',
  int? firstYear,
  int? lastYear,
}) {
  final last = lastYear ?? lastVehicleYear();
  final first = firstYear ?? kFirstVehicleYear;
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _YearPickerSheet(
      title: title,
      years: [for (var y = last; y >= first; y--) y],
      selected: selected,
    ),
  );
}

class _YearPickerSheet extends StatefulWidget {
  const _YearPickerSheet({
    required this.title,
    required this.years,
    required this.selected,
  });

  final String title;
  final List<int> years;
  final int? selected;

  @override
  State<_YearPickerSheet> createState() => _YearPickerSheetState();
}

class _YearPickerSheetState extends State<_YearPickerSheet> {
  static const double _rowHeight = 56;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final index = widget.selected == null
        ? 0
        : widget.years.indexOf(widget.selected!);
    // Start with the chosen year near the top, one row of context above it.
    final offset = index <= 0 ? 0.0 : (index - 1) * _rowHeight;
    _scroll = ScrollController(initialScrollOffset: offset);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.6;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: TextStyles.t1.copyWith(color: colors.textPrimary),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                controller: _scroll,
                itemExtent: _rowHeight,
                itemCount: widget.years.length,
                itemBuilder: (context, i) {
                  final year = widget.years[i];
                  final isSelected = year == widget.selected;
                  return Semantics(
                    inMutuallyExclusiveGroup: true,
                    checked: isSelected,
                    button: true,
                    child: ListTile(
                      minTileHeight: _rowHeight,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 24,
                      ),
                      title: Text(
                        '$year',
                        style: TextStyles.h3.copyWith(
                          fontSize: 16,
                          color: colors.textPrimary,
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(Icons.check, color: colors.accent)
                          : const SizedBox.shrink(),
                      onTap: () => Navigator.of(context).pop(year),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
