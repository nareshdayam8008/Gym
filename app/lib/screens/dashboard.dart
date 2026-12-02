import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final key = GlobalKey<LoaderState>();
  @override
  Widget build(BuildContext context) {
    return Loader<Map<String, dynamic>>(
      key: key,
      load: () async => Map<String, dynamic>.from(await api.get('/dashboard')),
      builder: (c, d, reload) => _Body(d: d, reload: reload),
    );
  }
}

class _Body extends StatelessWidget {
  final Map<String, dynamic> d;
  final VoidCallback reload;
  const _Body({required this.d, required this.reload});

  @override
  Widget build(BuildContext context) {
    final cards = d['cards'], charts = d['charts'], att = d['attention'], wa = d['whatsapp'];
    final isAdmin = context.watch<AuthState>().isAdmin;
    final w = MediaQuery.sizeOf(context).width;
    final cols = w >= 1100 ? 4 : 2;
    Future<void> open(Widget f) async {
      final r = await showForm(context, f);
      if (r != null && r != false) reload();
    }

    return PageBody(onRefresh: () async => reload(), children: [
      PageHeader('Dashboard', subtitle: 'Today: ${fmtDate(d['today'])}'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(onPressed: () async {
          final r = await showForm(context, const MemberForm());
          if (r is Map && context.mounted) context.go('/members/${r['id']}');
        }, icon: const Icon(Icons.person_add_alt), label: const Text('Add Member')),
        OutlinedButton.icon(onPressed: () => open(const PaymentForm()), icon: const Icon(Icons.payments_outlined), label: const Text('Add Payment')),
        if (isAdmin) OutlinedButton.icon(onPressed: () => open(const PlanForm()), icon: const Icon(Icons.post_add), label: const Text('Create Plan')),
        OutlinedButton.icon(onPressed: () => open(const AssignPlanForm(renew: true)), icon: const Icon(Icons.autorenew), label: const Text('Renew Membership')),
        OutlinedButton.icon(onPressed: () => context.go('/expiry?tab=expiring'), icon: const Icon(Icons.event_note), label: const Text('View Expiring Plans')),
        OutlinedButton.icon(onPressed: () => context.go('/expiry?tab=expired'), icon: const Icon(Icons.event_busy), label: const Text('View Expired Plans')),
      ]),
      const SizedBox(height: 16),
      Grid(columns: cols, children: [
        StatTile(label: 'Total Members', value: '${cards['total_members']}', icon: Icons.people_outline, color: brand, sub: '${cards['inactive']} inactive/suspended', onTap: () => context.go('/members')),
        StatTile(label: 'Active Members', value: '${cards['active_members']}', icon: Icons.how_to_reg_outlined, color: okGreen, onTap: () => context.go('/members?status=active')),
        StatTile(label: 'Expiring Soon', value: '${cards['expiring_soon']}', icon: Icons.warning_amber_rounded, color: warnAmber, sub: 'within ${cards['expiring_soon_days']} days', onTap: () => context.go('/expiry?tab=expiring')),
        StatTile(label: 'Expired Plans', value: '${cards['expired']}', icon: Icons.person_off_outlined, color: badRed, onTap: () => context.go('/expiry?tab=expired')),
        StatTile(label: 'Total Payments', value: inr(cards['total_payments']), icon: Icons.account_balance_wallet_outlined, color: Colors.blue, sub: 'collected all time', onTap: () => context.go('/payments')),
        StatTile(label: 'Pending Payments', value: inr(cards['pending_payments']), icon: Icons.hourglass_bottom, color: Colors.orange, sub: '${cards['pending_members']} member(s)', onTap: () => context.go('/members?pendingPayment=1')),
        StatTile(label: 'This Month Revenue', value: inr(cards['month_revenue']), icon: Icons.trending_up, color: okGreen, sub: 'Today: ${inr(cards['today_revenue'])}'),
        StatTile(label: 'Renewal Msgs Pending', value: '${wa['renewal_pending']}', icon: Icons.chat_outlined, color: const Color(0xFF16A34A), onTap: () => context.go('/whatsapp')),
      ]),
      const SizedBox(height: 16),
      SectionCard(
        title: 'WhatsApp Renewal Messages',
        actions: [TextButton(onPressed: () => context.go('/whatsapp'), child: const Text('Open'))],
        child: Grid(columns: cols, children: [
          _mini('Renewal Messages Pending', wa['renewal_pending'], Icons.chat_bubble_outline, warnAmber),
          _mini('Messages Sent Today', wa['sent_today'], Icons.send, Colors.blue),
          _mini('Delivered', wa['delivered_today'], Icons.done_all, okGreen),
          _mini('Failed', wa['failed_today'], Icons.cancel_outlined, badRed),
        ]),
      ),
      const SizedBox(height: 16),
      Grid(columns: w >= 1100 ? 3 : 1, children: [
        _Attention(title: '⚠️ Plan Expiring Soon', items: att['expiring'], empty: 'No plans expiring soon', link: '/expiry?tab=expiring',
            line: (m) => '${m['full_name']} – ${m['days_remaining'] == 0 ? 'Plan expires today' : 'Plan expires in ${m['days_remaining']} day${m['days_remaining'] == 1 ? '' : 's'}'}',
            sub: (m) => '${m['plan_name']} · Expiry Date: ${fmtDate(m['expiry_date'])}'),
        _Attention(title: '⛔ Expired', items: att['expired'], empty: 'No expired plans', link: '/expiry?tab=expired',
            line: (m) => '${m['full_name']} – Plan expired on ${fmtDate(m['expiry_date'])}', sub: (m) => '${m['plan_name']} · ${daysText(m['days_remaining'])}'),
        _Attention(title: '💰 Pending Payments', items: att['dues'], empty: 'No pending payments', link: '/members?pendingPayment=1',
            line: (m) => '${m['full_name']} – ${inr(m['pending'])} pending', sub: (m) => '${m['phone']}'),
      ]),
      const SizedBox(height: 16),
      Grid(columns: w >= 1000 ? 2 : 1, children: [
        SectionCard(title: 'Monthly Revenue (last 12 months)', child: _MonthlyBars(data: charts['revenue'], field: 'revenue', money: true)),
        SectionCard(title: 'New Members per Month', child: _MonthlyBars(data: charts['new_members'], field: 'members')),
        SectionCard(title: 'Active vs Expired Memberships', child: _StatusDonut(data: charts['status'])),
        SectionCard(title: 'Plan-wise Member Distribution (active)', child: _PlanBars(data: charts['plans'])),
      ]),
    ]);
  }

  Widget _mini(String l, dynamic v, IconData i, Color c) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(i, color: c, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l, style: const TextStyle(fontSize: 12, color: Colors.black54)),
            Text('$v', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ])),
        ]),
      );
}

class _Attention extends StatelessWidget {
  final String title, empty, link;
  final List items;
  final String Function(dynamic) line, sub;
  const _Attention({required this.title, required this.items, required this.empty, required this.link, required this.line, required this.sub});
  @override
  Widget build(BuildContext context) => SectionCard(
        title: title,
        padding: EdgeInsets.zero,
        actions: [TextButton(onPressed: () => context.go(link), child: const Text('View all'))],
        child: items.isEmpty
            ? Padding(padding: const EdgeInsets.all(20), child: Text(empty, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)))
            : Column(children: [
                for (final m in items)
                  ListTile(dense: true, title: Text(line(m), style: const TextStyle(fontWeight: FontWeight.w500)), subtitle: Text(sub(m)),
                      onTap: () => context.go('/members/${m['member_id']}')),
              ]),
      );
}

String _compact(num v, bool money) {
  final s = v >= 100000 ? '${(v / 100000).toStringAsFixed(1)}L' : v >= 1000 ? '${(v / 1000).toStringAsFixed(v >= 10000 ? 0 : 1)}k' : v.toStringAsFixed(0);
  return money ? '₹$s' : s;
}

class _MonthlyBars extends StatelessWidget {
  final List data;
  final String field;
  final bool money;
  const _MonthlyBars({required this.data, required this.field, this.money = false});
  @override
  Widget build(BuildContext context) {
    final values = [for (final d in data) (d[field] as num).toDouble()];
    final maxV = values.fold<double>(0, (a, b) => b > a ? b : a);
    final top = maxV == 0 ? 1.0 : maxV * 1.15;
    return SizedBox(
      height: 230,
      child: BarChart(BarChartData(
        maxY: top,
        gridData: FlGridData(drawVerticalLine: false, horizontalInterval: top / 4, getDrawingHorizontalLine: (_) => const FlLine(color: Color(0xFFE2E8F0), strokeWidth: 1)),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(), rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 44, interval: top / 4,
              getTitlesWidget: (v, m) => v == m.max ? const SizedBox.shrink() : Text(_compact(v, money), style: const TextStyle(fontSize: 10, color: Colors.black54)))),
          bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 22,
              getTitlesWidget: (v, m) => v.toInt() % 2 == 1 ? const SizedBox.shrink()
                  : Padding(padding: const EdgeInsets.only(top: 4), child: Text(monthLabel(data[v.toInt()]['month']), style: const TextStyle(fontSize: 10, color: Colors.black54))))),
        ),
        barTouchData: BarTouchData(touchTooltipData: BarTouchTooltipData(
          getTooltipColor: (_) => const Color(0xFF0F172A),
          getTooltipItem: (g, gi, r, ri) => BarTooltipItem('${monthLabel(data[g.x]['month'])}\n${money ? inr(r.toY) : r.toY.toInt()}', const TextStyle(color: Colors.white, fontSize: 12)),
        )),
        barGroups: [
          for (var i = 0; i < values.length; i++)
            BarChartGroupData(x: i, barRods: [BarChartRodData(toY: values[i], color: chartBlue, width: 14, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))]),
        ],
      )),
    );
  }
}

class _StatusDonut extends StatelessWidget {
  final List data;
  const _StatusDonut({required this.data});
  static const colors = {'Active': okGreen, 'Expiring Soon': warnAmber, 'Expired': badRed};
  @override
  Widget build(BuildContext context) {
    final total = data.fold<num>(0, (a, b) => a + b['value']);
    final legend = Column(mainAxisSize: MainAxisSize.min, children: [
      for (final s in data)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: colors[s['name']], borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 8),
            Expanded(child: Text(s['name'])),
            Text('${s['value']}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ]),
        ),
    ]);
    final chart = SizedBox(
      height: 200,
      width: 200,
      child: total == 0
          ? const Center(child: Text('No data'))
          : PieChart(PieChartData(sectionsSpace: 2, centerSpaceRadius: 55, sections: [
              for (final s in data)
                if ((s['value'] as num) > 0) PieChartSectionData(value: (s['value'] as num).toDouble(), color: colors[s['name']], radius: 34, showTitle: false),
            ])),
    );
    return LayoutBuilder(builder: (c, box) => box.maxWidth > 480
        ? Row(children: [chart, const SizedBox(width: 20), Expanded(child: legend)])
        : Column(children: [chart, const SizedBox(height: 12), legend]));
  }
}

class _PlanBars extends StatelessWidget {
  final List data;
  const _PlanBars({required this.data});
  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) return const EmptyState('No active memberships');
    final maxV = data.fold<num>(1, (a, b) => (b['value'] as num) > a ? b['value'] : a);
    return Column(children: [
      for (final p in data)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Tooltip(
            message: '${p['name']}: ${p['value']} active members',
            child: Row(children: [
              SizedBox(width: 120, child: Text(p['name'], style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
              Expanded(
                child: LayoutBuilder(builder: (c, box) => Align(
                      alignment: Alignment.centerLeft,
                      child: Container(height: 20, width: (box.maxWidth - 30) * (p['value'] / maxV),
                          decoration: BoxDecoration(color: chartBlue, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
                    )),
              ),
              SizedBox(width: 30, child: Text('${p['value']}', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
            ]),
          ),
        ),
    ]);
  }
}

