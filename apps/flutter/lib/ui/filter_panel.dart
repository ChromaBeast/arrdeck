import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// One dropdown in a [FilterPanel]. The first option is "no filter".
class FilterChoice {
  const FilterChoice(this.key, this.label, this.options);
  final String key, label;
  final Map<String, String> options;
}

/// A "Filters" button that unfolds dropdowns (and an optional text filter).
/// [picks] holds only the choices that differ from their first option.
class FilterPanel extends StatefulWidget {
  const FilterPanel({
    super.key,
    required this.choices,
    required this.picks,
    required this.onChanged,
    this.search,
  });
  final List<FilterChoice> choices;
  final Map<String, String> picks;
  final ValueChanged<Map<String, String>> onChanged;
  final TextEditingController? search;

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  bool open = false;

  void _set(String key, String value, String none) {
    final next = {...widget.picks};
    if (value == none) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final active =
        widget.picks.length +
        ((widget.search?.text.trim().isNotEmpty ?? false) ? 1 : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Btn(
              active == 0 ? 'Filters' : 'Filters ($active)',
              compact: true,
              onTap: () => setState(() => open = !open),
            ),
            if (active > 0) ...[
              const SizedBox(width: 8),
              Btn(
                'Clear filters',
                compact: true,
                kind: BtnKind.text,
                onTap: () {
                  widget.search?.clear();
                  widget.onChanged(const {});
                },
              ),
            ],
          ],
        ),
        if (open) ...[
          const SizedBox(height: 12),
          if (widget.search != null) ...[
            SearchField(
              controller: widget.search!,
              hint: 'Filter by name',
              autofocus: false,
              onChanged: (_) => widget.onChanged({...widget.picks}),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final c in widget.choices)
                SizedBox(
                  width: wide ? 210 : 150,
                  child: Select<String>(
                    label: c.label,
                    value: widget.picks[c.key] ?? c.options.keys.first,
                    items: {
                      ...c.options,
                      if (widget.picks[c.key] case final gone?)
                        if (!c.options.containsKey(gone)) gone: gone,
                    },
                    onChanged: (v) => _set(c.key, v, c.options.keys.first),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
