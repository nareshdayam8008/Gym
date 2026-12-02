import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});
  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  Map<String, dynamic> f = {'page': 1, 'entity': ''};
  Timer? _deb;
  void set(String k, dynamic v) => setState(() => f = {...f, k: v, if (k != 'page') 'page': 1});

  Widget changes(dynamic a) {
    Map? dec(String? s) => s == null ? null : (jsonDecode(s) is Map ? jsonDecode(s) : null);
    final o = dec(a['old_value']), n = dec(a['new_value']);
    if (o == null && n == null) return const Text('—');
    final keys = {...?o?.keys, ...?n?.keys}.take(5);
    String v(dynamic x) => x == null || x == '' ? '∅' : x is Map || x is List ? jsonEncode(x) : '$x';
    return SizedBox(
      width: 280,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final k in keys)
          Text.rich(TextSpan(style: const TextStyle(fontSize: 11), children: [
            TextSpan(text: '$k: ', style: const TextStyle(color: Colors.black45)),
            if (o != null && o.containsKey(k)) TextSpan(text: v(o[k]), style: const TextStyle(color: badRed, decoration: TextDecoration.lineThrough)),
            if (o != null && o.containsKey(k)) const TextSpan(text: ' → '),
            TextSpan(text: n != null && n.containsKey(k) ? v(n[k]) : '', style: const TextStyle(color: Color(0xFF047857))),
          ]), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageBody(children: [
      const PageHeader('Audit Log', subtitle: 'Every important administrative action, who did it and what changed'),
      SectionCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              SizedBox(width: 260, child: TextField(decoration: const InputDecoration(hintText: 'Search action or user', prefixIcon: Icon(Icons.search)),
                  onChanged: (v) { _deb?.cancel(); _deb = Timer(const Duration(milliseconds: 300), () => set('q', v)); })),
              SizedBox(width: 200, child: DropdownButtonFormField<String>(value: f['entity'], decoration: const InputDecoration(labelText: 'Area'),
                  items: [const DropdownMenuItem(value: '', child: Text('All areas')),
                    for (final x in ['member', 'membership', 'payment', 'plan', 'whatsapp_message', 'whatsapp_template', 'settings', 'user', 'report'])
                      DropdownMenuItem(value: x, child: Text(cap(x.replaceAll('_', ' '))))],
                  onChanged: (v) => set('entity', v))),
              SizedBox(width: 170, child: DateField(label: 'From', value: f['from'], onChanged: (v) => set('from', v))),
              SizedBox(width: 170, child: DateField(label: 'To', value: f['to'], onChanged: (v) => set('to', v))),
            ]),
          ),
          const Divider(height: 1),
          Loader<Map>(
            deps: f.toString(),
            load: () async => await api.get('/audit', f),
            builder: (c, d, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ResponsiveTable(
                rows: d['data'] as List, empty: 'No audit entries',
                columns: [
                  Col('Date / Time', (a) => Text(fmtDateTime(a['created_at']), style: const TextStyle(fontSize: 12))),
                  Col('User', (a) => Text(a['user_name'] ?? '')),
                  Col('Action', (a) => SizedBox(width: 340, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a['description'], maxLines: 2, overflow: TextOverflow.ellipsis),
                        Text(a['action'], style: const TextStyle(fontSize: 11, color: Colors.black45)),
                      ]))),
                  Col('Member', (a) => a['member_id'] == null ? const Text('—')
                      : InkWell(onTap: () => context.go('/members/${a['member_id']}'), child: Text(a['member_name'] ?? '', style: const TextStyle(color: brand)))),
                  Col('Previous → New value', changes),
                ],
                mobileCard: (a) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(a['description']),
                  Text('${a['user_name']} · ${fmtDateTime(a['created_at'])}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  changes(a),
                ]),
              ),
              Pager(page: d['page'], pageSize: d['pageSize'], total: d['total'], onPage: (p) => set('page', p)),
            ]),
          ),
        ]),
      ),
    ]);
  }
}
