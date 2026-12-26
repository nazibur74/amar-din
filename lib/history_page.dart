/// Search, change history and the bin.
library;

import 'package:flutter/material.dart';

import 'checks.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';
import 'util.dart';
import 'lang.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _text = '';
  String? _kind;
  DateTimeRange? _range;

  @override
  Widget build(BuildContext context) {
    final active = _text.trim().isNotEmpty || _kind != null || _range != null;
    final found = active
        ? search(store, _text, kind: _kind, from: _range?.start, to: _range?.end)
        : const <Rec>[];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: InputDecoration(
              hintText: tr('Search everything'), border: InputBorder.none),
          onChanged: (v) => setState(() => _text = v),
        ),
      ),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            InputChip(
              avatar: const Icon(Icons.event_outlined, size: 18),
              label: Txt(_range == null
                  ? 'Any date'
                  : tr('{0} to {1}', [
                      digits(dayKey(_range!.start)),
                      digits(dayKey(_range!.end))
                    ])),
              onPressed: () async {
                final r = await showDateRangePicker(
                    context: context,
                    initialDateRange: _range,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100));
                if (r != null && mounted) setState(() => _range = r);
              },
              onDeleted:
                  _range == null ? null : () => setState(() => _range = null),
            ),
            for (final e in kindNames.entries)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: FilterChip(
                    label: Txt(e.value),
                    selected: _kind == e.key,
                    onSelected: (v) =>
                        setState(() => _kind = v ? e.key : null)),
              ),
          ]),
        ),
        Expanded(
          child: found.isEmpty
              ? Center(
                  child: Txt(active
                      ? 'Nothing found.'
                      : 'Type a word, or choose a kind or date.'))
              : ListView.builder(
                  itemCount: found.length,
                  itemBuilder: (_, i) {
                    final r = found[i];
                    return ListTile(
                      title: Txt(describe(store, r.kind, r.id, r.v)),
                      subtitle:
                          Txt('${tr(kindNames[r.kind]!)}, ${fmtDate(dateOf(r))}'),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// Who changed what, and when.
class AuditPage extends StatelessWidget {
  const AuditPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Txt('Change history')),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final all = store.all('audit').toList()
              ..sort((a, b) => b.created.compareTo(a.created));
            if (all.isEmpty) {
              return const Center(child: Txt('No changes yet.'));
            }
            return ListView.builder(
              itemCount: all.length,
              itemBuilder: (_, i) => _tile(all[i]),
            );
          },
        ),
      );

  Widget _tile(Rec a) {
    String? line(String key) {
      final v = a.v[key];
      if (v is! Map) return null;
      return describe(
          store, a.s('kind'), a.s('of'), Map<String, dynamic>.from(v));
    }

    final before = line('before');
    final after = line('after');
    return ListTile(
      isThreeLine: true,
      title: Txt('${tr(a.s('action'))}: ${tr(kindNames[a.s('kind')] ?? a.s('kind'))}'),
      subtitle: Txt([
        if (before != null) tr('Before: {0}', [before]),
        if (after != null) tr('Now: {0}', [after]),
        if (a.s('reason').isNotEmpty) tr('Reason: {0}', [a.s('reason')]),
        '${a.s('by')}, ${fmtDate(a.created)}, ${fmtTime(a.created)}',
      ].join('\n')),
    );
  }
}

class BinPage extends StatelessWidget {
  const BinPage({super.key});

  @override
  Widget build(BuildContext context) => LivePage(
        title: 'Bin',
        build2: (context) {
          final all = store.bin.toList()
            ..sort((a, b) => b.deleted!.compareTo(a.deleted!));
          return [
            const Txt('Deleted records stay here for 30 days.'),
            const SizedBox(height: 8),
            if (all.isEmpty) const Txt('The bin is empty.'),
            for (final r in all)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Txt(describe(store, r.kind, r.id, r.v)),
                subtitle: Txt(tr('{0}, deleted {1}',
                    [tr(kindNames[r.kind] ?? r.kind), fmtDate(r.deleted!)])),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      tooltip: tr('Restore'),
                      onPressed: () =>
                          act(context, 'Restored', () => store.restore(r)),
                      icon: const Icon(Icons.restore)),
                  IconButton(
                      tooltip: tr('Delete forever'),
                      onPressed: () async {
                        if (await confirm(context, 'Delete forever?',
                            'This cannot be undone.', 'Delete')) {
                          store.purge(r);
                        }
                      },
                      icon: const Icon(Icons.delete_forever_outlined)),
                ]),
              ),
          ];
        },
      );
}
