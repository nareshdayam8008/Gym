import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class MembersScreen extends StatefulWidget {
  final Map<String, String> initial;
  const MembersScreen({super.key, this.initial = const {}});
  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  late Map<String, dynamic> f = {...widget.initial, 'page': 1};
  final q = TextEditingController();
  Timer? _deb;
  bool showFilters = false;
  List plans = [];

  @override
  void initState() {
    super.initState();
    api.get('/plans').then((r) => mounted ? setState(() => plans = r) : null);
  }

  void set(String k, dynamic v) => setState(() => f = {...f, k: v, if (k != 'page') 'page': 1});

  @override
  Widget build(BuildContext context) {
    const statuses = [('', 'All'), ('active', 'Active'), ('expiring', 'Expiring Soon'), ('expired', 'Expired'), ('inactive', 'Inactive'), ('suspended', 'Suspended'), ('no_plan', 'No Plan')];
    return PageBody(children: [
      PageHeader('Members', actions: [
        FilledButton.icon(
          onPressed: () async {
            final r = await showForm(context, const MemberForm());
            if (r is Map && context.mounted) context.go('/members/${r['id']}');
          },
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Add Member'),
        ),
      ]),
      SectionCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(
                  width: 360,
                  child: TextField(
                    controller: q,
                    decoration: const InputDecoration(hintText: 'Search by name, phone, member ID or email', prefixIcon: Icon(Icons.search)),
                    onChanged: (v) { _deb?.cancel(); _deb = Timer(const Duration(milliseconds: 300), () => set('q', v)); },
                  ),
                ),
                OutlinedButton.icon(onPressed: () => setState(() => showFilters = !showFilters), icon: const Icon(Icons.filter_list), label: const Text('Filters')),
                FilterChip(label: const Text('Pending payment'), selected: f['pendingPayment'] == '1', onSelected: (v) => set('pendingPayment', v ? '1' : '')),
              ]),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final s in statuses)
                    Padding(padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(label: Text(s.$2), selected: (f['status'] ?? '') == s.$1, onSelected: (_) => set('status', s.$1))),
                ]),
              ),
              if (showFilters) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  SizedBox(width: 200, child: DropdownButtonFormField<String>(
                    value: (f['planId'] ?? '').toString().isEmpty ? null : f['planId'].toString(),
                    decoration: const InputDecoration(labelText: 'Plan'),
                    items: [const DropdownMenuItem(value: '', child: Text('All plans')), for (final p in plans) DropdownMenuItem(value: '${p['id']}', child: Text(p['name']))],
                    onChanged: (v) => set('planId', v),
                  )),
                  SizedBox(width: 180, child: DateField(label: 'Expiry from', value: f['expiryFrom'], onChanged: (v) => set('expiryFrom', v))),
                  SizedBox(width: 180, child: DateField(label: 'Expiry to', value: f['expiryTo'], onChanged: (v) => set('expiryTo', v))),
                  SizedBox(width: 180, child: DropdownButtonFormField<String>(
                    value: f['sort'] ?? '',
                    decoration: const InputDecoration(labelText: 'Sort'),
                    items: const [DropdownMenuItem(value: '', child: Text('Newest first')), DropdownMenuItem(value: 'name', child: Text('Name A–Z')),
                      DropdownMenuItem(value: 'expiry', child: Text('Expiry date')), DropdownMenuItem(value: 'code', child: Text('Member ID'))],
                    onChanged: (v) => set('sort', v),
                  )),
                  TextButton.icon(onPressed: () => setState(() { f = {'page': 1}; q.clear(); }), icon: const Icon(Icons.clear), label: const Text('Clear filters')),
                ]),
              ],
            ]),
          ),
          const Divider(height: 1),
          Loader<Map>(
            deps: f.toString(),
            load: () async => await api.get('/members', {...f, 'pageSize': 15}),
            builder: (c, d, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ResponsiveTable(
                rows: d['data'] as List,
                empty: 'No members match your search',
                onTap: (m) => context.go('/members/${m['id']}'),
                columns: [
                  Col('Member', (m) => Row(children: [
                        MemberAvatar(id: m['id'], name: m['full_name'], photo: m['photo_path'], radius: 16),
                        const SizedBox(width: 10),
                        Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m['full_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(m['member_code'], style: const TextStyle(fontSize: 12, color: Colors.black54)),
                        ]),
                      ])),
                  Col('Phone', (m) => Text(m['phone'])),
                  Col('Current Plan', (m) => Text(m['plan_name'] ?? '—')),
                  Col('Expiry', (m) => m['expiry_date'] == null ? const Text('—') : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(fmtDate(m['expiry_date'])), Text(daysText(m['days_remaining']), style: const TextStyle(fontSize: 12, color: Colors.black54))])),
                  Col('Status', (m) => StatusBadge(m['state'])),
                  Col('Payment', (m) => (m['pending'] as num) > 0 ? StatusBadge('pending', label: '${inr(m['pending'])} due')
                      : (m['total_paid'] as num) > 0 ? const StatusBadge('paid') : const Text('—')),
                ],
                mobileCard: (m) => Row(children: [
                  MemberAvatar(id: m['id'], name: m['full_name'], photo: m['photo_path']),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m['full_name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${m['member_code']} · ${m['phone']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    Text('${m['plan_name'] ?? 'No plan'}${m['expiry_date'] != null ? ' · ${fmtDate(m['expiry_date'])}' : ''}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ])),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    StatusBadge(m['state']),
                    if ((m['pending'] as num) > 0) Padding(padding: const EdgeInsets.only(top: 4), child: StatusBadge('pending', label: '${inr(m['pending'])} due')),
                  ]),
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
