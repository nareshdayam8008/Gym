import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/download.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String type = 'membership', busy = '';
  String from = isoDate(DateTime.now().subtract(const Duration(days: 29))), to = todayIso();
  Map<String, dynamic> get query => type == 'expiry' ? {} : {'from': from, 'to': to};

  Future<void> export(String fmt, String mime) async {
    setState(() => busy = fmt);
    try {
      final bytes = await api.bytes('/reports/$type', {...query, 'format': fmt});
      await saveFile(bytes, '$type-report.$fmt', mime);
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  void preset(int days, {bool month = false, bool year = false}) {
    final now = DateTime.now();
    setState(() {
      to = todayIso();
      from = month ? isoDate(DateTime(now.year, now.month, 1)) : year ? isoDate(DateTime(now.year, 1, 1)) : isoDate(now.subtract(Duration(days: days)));
    });
  }

  Widget exportBtn(String label, String fmt, String mime, IconData icon) => OutlinedButton.icon(
        onPressed: busy.isNotEmpty ? null : () => export(fmt, mime),
        icon: busy == fmt ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(icon, size: 18),
        label: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return PageBody(children: [
      PageHeader('Reports', actions: [
        exportBtn('Excel', 'xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', Icons.grid_on),
        exportBtn('CSV', 'csv', 'text/csv', Icons.description_outlined),
        exportBtn('PDF', 'pdf', 'application/pdf', Icons.picture_as_pdf_outlined),
      ]),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'membership', label: Text('Membership')), ButtonSegment(value: 'revenue', label: Text('Revenue')), ButtonSegment(value: 'expiry', label: Text('Expiry'))],
          selected: {type},
          onSelectionChanged: (s) => setState(() => type = s.first),
        ),
      ),
      const SizedBox(height: 12),
      if (type != 'expiry')
        SectionCard(
          child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(width: 180, child: DateField(label: 'From', value: from, last: parseIso(to), onChanged: (v) => setState(() => from = v))),
            SizedBox(width: 180, child: DateField(label: 'To', value: to, first: parseIso(from), onChanged: (v) => setState(() => to = v))),
            TextButton(onPressed: () => preset(0), child: const Text('Today')),
            TextButton(onPressed: () => preset(6), child: const Text('Last 7 days')),
            TextButton(onPressed: () => preset(0, month: true), child: const Text('This month')),
            TextButton(onPressed: () => preset(29), child: const Text('Last 30 days')),
            TextButton(onPressed: () => preset(0, year: true), child: const Text('This year')),
          ]),
        ),
      const SizedBox(height: 12),
      Loader<Map>(
        deps: '$type$query',
        load: () async => await api.get('/reports/$type', query),
        builder: (c, r, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${r['title']} · ${r['subtitle']}', style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 10),
          Grid(columns: w >= 900 ? 4 : 2, children: [
            for (final s in r['summary']) StatTile(label: s['label'], value: '${s['value']}', icon: Icons.insights, color: brand),
          ]),
          const SizedBox(height: 12),
          for (final t in r['tables']) ...[
            SectionCard(
              title: '${t['title']} (${(t['rows'] as List).length})',
              padding: EdgeInsets.zero,
              child: ResponsiveTable(
                rows: t['rows'] as List, empty: 'No records for this period',
                columns: [
                  for (final col in t['columns'])
                    Col(col['label'], (row) => Text(col['money'] == true ? inr(row[col['key']]) : '${row[col['key']] ?? ''}'), numeric: col['money'] == true),
                ],
                mobileCard: (row) => Wrap(spacing: 12, runSpacing: 4, children: [
                  for (final col in t['columns'])
                    Text('${col['label']}: ${col['money'] == true ? inr(row[col['key']]) : row[col['key']] ?? ''}', style: const TextStyle(fontSize: 13)),
                ]),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ]),
      ),
    ]);
  }
}
