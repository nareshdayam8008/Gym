import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class ExpiryScreen extends StatefulWidget {
  final String tab;
  const ExpiryScreen({super.key, required this.tab});
  @override
  State<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends State<ExpiryScreen> {
  late String tab = widget.tab;
  int days = 7, rev = 0;
  static const tabs = {'expiring': 'Expiring Soon', 'expired': 'Expired', 'active': 'Active', 'upcoming': 'Starting Later'};

  @override
  void didUpdateWidget(covariant ExpiryScreen old) {
    super.didUpdateWidget(old);
    if (old.tab != widget.tab) tab = widget.tab;
  }

  String state(int d) => d < 0 ? 'expired' : d <= 7 ? 'expiring' : 'active';

  Future<void> open(Widget f) async {
    if (await showForm(context, f) == true) setState(() => rev++);
  }

  Widget actions(dynamic r) => Wrap(spacing: 4, children: [
        OutlinedButton.icon(onPressed: () => open(WhatsAppSendForm(memberId: r['member_id'])), icon: const Icon(Icons.chat_outlined, size: 16), label: const Text('WhatsApp')),
        if (tab != 'upcoming')
          FilledButton.icon(
              onPressed: () => open(AssignPlanForm(renew: true, member: {'id': r['member_id'], 'full_name': r['full_name'], 'member_code': r['member_code']})),
              icon: const Icon(Icons.autorenew, size: 16), label: const Text('Renew')),
      ]);

  @override
  Widget build(BuildContext context) {
    return PageBody(children: [
      const PageHeader('Expiry Management', subtitle: "Expiry status is calculated automatically from each member's latest plan"),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<String>(
          segments: [for (final t in tabs.entries) ButtonSegment(value: t.key, label: Text(t.value))],
          selected: {tab},
          onSelectionChanged: (s) => context.go('/expiry?tab=${s.first}'),
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        padding: EdgeInsets.zero,
        title: tabs[tab],
        actions: [
          if (tab == 'expiring')
            DropdownButton<int>(value: days, underline: const SizedBox(), onChanged: (v) => setState(() => days = v!),
                items: const [DropdownMenuItem(value: 3, child: Text('Within 3 days')), DropdownMenuItem(value: 7, child: Text('Within 7 days')),
                  DropdownMenuItem(value: 15, child: Text('Within 15 days')), DropdownMenuItem(value: 30, child: Text('Within 30 days'))]),
        ],
        child: Loader<List>(
          deps: '$tab$days$rev',
          load: () async => await api.get('/memberships/expiry', {'category': tab, 'days': days}),
          builder: (c, rows, _) => ResponsiveTable(
            rows: rows, empty: 'No members in this category',
            columns: [
              Col('Member', (r) => InkWell(onTap: () => context.go('/members/${r['member_id']}'),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r['full_name'], style: const TextStyle(color: brand, fontWeight: FontWeight.w600)),
                    Text('${r['member_code']} · ${r['phone']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  ]))),
              Col('Plan', (r) => Text(r['plan_name'])),
              Col('Expiry Date', (r) => Text(fmtDate(r['expiry_date']), style: const TextStyle(fontWeight: FontWeight.w600))),
              Col('Days', (r) => Text(tab == 'upcoming' ? '—' : daysText(r['days_remaining']))),
              Col('Status', (r) => StatusBadge(tab == 'upcoming' ? 'upcoming' : state(r['days_remaining']))),
              Col('Dues', (r) => Text((r['pending'] as num) > 0 ? inr(r['pending']) : '—', style: const TextStyle(color: Color(0xFFC2410C)))),
              Col('', actions),
            ],
            mobileCard: (r) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: InkWell(onTap: () => context.go('/members/${r['member_id']}'),
                    child: Text(r['full_name'], style: const TextStyle(fontWeight: FontWeight.w600, color: brand)))),
                StatusBadge(tab == 'upcoming' ? 'upcoming' : state(r['days_remaining'])),
              ]),
              Text('${r['plan_name']} · ${fmtDate(r['expiry_date'])} · ${daysText(r['days_remaining'])}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 6),
              actions(r),
            ]),
          ),
        ),
      ),
    ]);
  }
}
