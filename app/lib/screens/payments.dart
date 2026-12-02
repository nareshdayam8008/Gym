import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class PaymentsScreen extends StatefulWidget {
  const PaymentsScreen({super.key});
  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen> {
  int tab = 0, rev = 0;
  Map<String, dynamic> f = {'page': 1};
  Timer? _deb;
  void set(String k, dynamic v) => setState(() => f = {...f, k: v, if (k != 'page') 'page': 1});

  Future<void> open(Widget form) async {
    if (await showForm(context, form) == true) setState(() => rev++);
  }

  @override
  Widget build(BuildContext context) {
    return PageBody(children: [
      PageHeader('Payments', actions: [FilledButton.icon(onPressed: () => open(const PaymentForm()), icon: const Icon(Icons.add), label: const Text('Add Payment'))]),
      SegmentedButton<int>(
        segments: const [ButtonSegment(value: 0, label: Text('All Payments')), ButtonSegment(value: 1, label: Text('Outstanding Balances'))],
        selected: {tab},
        onSelectionChanged: (s) => setState(() => tab = s.first),
      ),
      const SizedBox(height: 12),
      if (tab == 0)
        SectionCard(
          padding: EdgeInsets.zero,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                SizedBox(width: 280, child: TextField(decoration: const InputDecoration(hintText: 'Search member, payment ID, ref', prefixIcon: Icon(Icons.search)),
                    onChanged: (v) { _deb?.cancel(); _deb = Timer(const Duration(milliseconds: 300), () => set('q', v)); })),
                SizedBox(width: 160, child: DropdownButtonFormField<String>(value: f['status'] ?? '', decoration: const InputDecoration(labelText: 'Status'),
                    items: [const DropdownMenuItem(value: '', child: Text('All')), for (final s in payStatuses) DropdownMenuItem(value: s, child: Text(cap(s)))],
                    onChanged: (v) => set('status', v))),
                SizedBox(width: 170, child: DropdownButtonFormField<String>(value: f['method'] ?? '', decoration: const InputDecoration(labelText: 'Method'),
                    items: [const DropdownMenuItem(value: '', child: Text('All')), for (final m in methodLabel.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
                    onChanged: (v) => set('method', v))),
                SizedBox(width: 170, child: DateField(label: 'From', value: f['from'], onChanged: (v) => set('from', v))),
                SizedBox(width: 170, child: DateField(label: 'To', value: f['to'], onChanged: (v) => set('to', v))),
              ]),
            ),
            const Divider(height: 1),
            Loader<Map>(
              deps: '$f$rev',
              load: () async => await api.get('/payments', {...f, 'pageSize': 15}),
              builder: (c, d, reload) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(color: const Color(0xFFF8FAFC), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('Collected in this view: ${inr(d['collected'])}', style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF047857)))),
                ResponsiveTable(
                  rows: d['data'] as List, empty: 'No payments found',
                  onTap: (p) => open(EditPaymentForm(payment: Map<String, dynamic>.from(p))),
                  columns: [
                    Col('Date', (p) => Text(fmtDate(p['payment_date']))),
                    Col('Payment ID', (p) => Text(p['payment_code'], style: const TextStyle(fontSize: 12, color: Colors.black54))),
                    Col('Member', (p) => InkWell(onTap: () => context.go('/members/${p['member_id']}'),
                        child: Text(p['full_name'], style: const TextStyle(color: brand, fontWeight: FontWeight.w600)))),
                    Col('Plan', (p) => Text(p['plan_name'] ?? 'Other')),
                    Col('Amount', (p) => Text(inr(p['amount'])), numeric: true),
                    Col('Discount', (p) => Text((p['discount'] as num) > 0 ? inr(p['discount']) : '—'), numeric: true),
                    Col('Final', (p) => Text(inr(p['final_amount'])), numeric: true),
                    Col('Paid', (p) => Text(inr(p['amount_paid']), style: const TextStyle(fontWeight: FontWeight.w600)), numeric: true),
                    Col('Method', (p) => Text(methodLabel[p['payment_method']] ?? '—')),
                    Col('Reference', (p) => Text(p['transaction_ref'] ?? '—', style: const TextStyle(fontSize: 12))),
                    Col('Status', (p) => StatusBadge(p['status'])),
                  ],
                  mobileCard: (p) => Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p['full_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${fmtDate(p['payment_date'])} · ${p['plan_name'] ?? 'Other'} · ${methodLabel[p['payment_method']] ?? '—'}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(inr(p['amount_paid']), style: const TextStyle(fontWeight: FontWeight.bold)),
                      StatusBadge(p['status']),
                    ]),
                  ]),
                ),
                Pager(page: d['page'], pageSize: d['pageSize'], total: d['total'], onPage: (p) => set('page', p)),
              ]),
            ),
          ]),
        )
      else
        SectionCard(
          padding: EdgeInsets.zero,
          child: Loader<List>(
            deps: rev,
            load: () async => await api.get('/payments/outstanding'),
            builder: (c, rows, _) => ResponsiveTable(
              rows: rows, empty: 'No outstanding balances 🎉',
              columns: [
                Col('Member', (o) => InkWell(onTap: () => context.go('/members/${o['member_id']}'),
                    child: Text(o['full_name'], style: const TextStyle(color: brand, fontWeight: FontWeight.w600)))),
                Col('Plan', (o) => Text(o['plan_name'])),
                Col('Period', (o) => Text('${fmtDate(o['start_date'])} – ${fmtDate(o['expiry_date'])}')),
                Col('Amount', (o) => Text(inr(o['final_amount'])), numeric: true),
                Col('Paid', (o) => Text(inr(o['paid'])), numeric: true),
                Col('Due', (o) => Text(inr(o['due']), style: const TextStyle(color: Color(0xFFC2410C), fontWeight: FontWeight.bold)), numeric: true),
                Col('', (o) => FilledButton(onPressed: () => _collect(o), child: const Text('Collect'))),
              ],
              mobileCard: (o) => Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(o['full_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${o['plan_name']} · Due ${inr(o['due'])}', style: const TextStyle(fontSize: 12, color: Color(0xFFC2410C))),
                ])),
                FilledButton(onPressed: () => _collect(o), child: const Text('Collect')),
              ]),
            ),
          ),
        ),
    ]);
  }

  void _collect(Map o) => open(PaymentForm(
        member: {'id': o['member_id'], 'full_name': o['full_name'], 'member_code': o['member_code']},
        membership: {'id': o['membership_id'], 'due': o['due']},
      ));
}
