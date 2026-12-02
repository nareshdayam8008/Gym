import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class WhatsAppScreen extends StatefulWidget {
  const WhatsAppScreen({super.key});
  @override
  State<WhatsAppScreen> createState() => _WhatsAppScreenState();
}

class _WhatsAppScreenState extends State<WhatsAppScreen> {
  int tab = 0, rev = 0;
  void changed() => setState(() => rev++);

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AuthState>().isAdmin;
    final w = MediaQuery.sizeOf(context).width;
    return PageBody(children: [
      PageHeader('WhatsApp Renewal Messages', subtitle: 'Personalised renewal reminders via the WhatsApp Business API', actions: [
        if (isAdmin) OutlinedButton.icon(onPressed: () => context.go('/settings?tab=whatsapp'), icon: const Icon(Icons.tune), label: const Text('Provider & automation')),
      ]),
      Loader<Map>(
        deps: rev,
        load: () async => await api.get('/whatsapp/stats'),
        builder: (c, s, _) => Grid(columns: w >= 900 ? 5 : 2, children: [
          for (final e in [('Sent Today', s['sent_today'], Icons.send, Colors.blue), ('Sent', s['sent'], Icons.check, Colors.blue),
            ('Delivered', s['delivered'], Icons.done_all, okGreen), ('Read', s['read'], Icons.visibility_outlined, brand), ('Failed', s['failed'], Icons.cancel_outlined, badRed)])
            StatTile(label: e.$1, value: '${e.$2 ?? 0}', icon: e.$3, color: e.$4),
        ]),
      ),
      const SizedBox(height: 16),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedButton<int>(
          segments: [
            const ButtonSegment(value: 0, label: Text('Renewal Messages')),
            const ButtonSegment(value: 1, label: Text('Message History')),
            if (isAdmin) const ButtonSegment(value: 2, label: Text('Message Templates')),
          ],
          selected: {tab},
          onSelectionChanged: (s) => setState(() => tab = s.first),
        ),
      ),
      const SizedBox(height: 12),
      if (tab == 0) _DueTable(rev: rev, onChanged: changed),
      if (tab == 1) _History(rev: rev, onChanged: changed),
      if (tab == 2) const _Templates(),
    ]);
  }
}

class _DueTable extends StatefulWidget {
  final int rev;
  final VoidCallback onChanged;
  const _DueTable({required this.rev, required this.onChanged});
  @override
  State<_DueTable> createState() => _DueTableState();
}

class _DueTableState extends State<_DueTable> {
  final sel = <int>{};
  bool busy = false;

  Future<void> bulk(List due, bool all) async {
    final ok = await confirmDialog(context,
        title: all ? 'Send to all due members?' : 'Send to ${sel.length} selected member(s)?',
        message: 'Each member receives the reminder that matches their days remaining. Members who already received this reminder, or who have not opted in, are skipped.',
        confirm: 'Send WhatsApp');
    if (ok == null) return;
    setState(() => busy = true);
    try {
      final r = await api.post('/whatsapp/send-bulk', all ? {'all': true} : {'memberIds': sel.toList()});
      final skipped = r['skipped'] as List;
      if (mounted) {
        toast(context, '${r['sent']} sent, ${r['failed']} failed, ${skipped.length} skipped'
            '${skipped.isEmpty ? '' : '\nSkipped: ${skipped.take(3).map((s) => '${s['name']} (${s['reason']})').join('; ')}${skipped.length > 3 ? '…' : ''}'}');
      }
      sel.clear();
      bumpNotifications();
      widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> preview(int id) async {
    if (await showForm(context, WhatsAppSendForm(memberId: id)) == true) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Loader<List>(
      deps: widget.rev,
      load: () async => await api.get('/whatsapp/due'),
      builder: (c, due, _) {
        final eligible = due.where((d) => d['eligible'] == true).map<int>((d) => d['member_id']).toList();
        Widget sendBtns(dynamic d) => Wrap(spacing: 4, children: [
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)), onPressed: d['eligible'] == true ? () => preview(d['member_id']) : null,
                  icon: const Icon(Icons.chat_outlined, size: 16), label: const Text('Send')),
              TextButton.icon(onPressed: () => preview(d['member_id']), icon: const Icon(Icons.visibility_outlined, size: 16), label: const Text('Preview')),
            ]);
        Widget member(dynamic d) => Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              InkWell(onTap: () => context.go('/members/${d['member_id']}'), child: Text(d['full_name'], style: const TextStyle(color: brand, fontWeight: FontWeight.w600))),
              Text(d['whatsapp_to'] != null ? '+${d['whatsapp_to']}' : d['phone'], style: const TextStyle(fontSize: 12, color: Colors.black54)),
              if (d['eligible'] != true) Text(d['ineligible_reason'], style: const TextStyle(fontSize: 11, color: badRed)),
            ]);
        Color dayColor(int n) => n < 0 ? badRed : n <= 3 ? const Color(0xFFB45309) : Colors.black87;
        return SectionCard(
          title: '${due.length} member(s) due for renewal',
          padding: EdgeInsets.zero,
          actions: [
            OutlinedButton.icon(onPressed: sel.isEmpty || busy ? null : () => bulk(due, false), icon: const Icon(Icons.send, size: 16), label: Text('Send to Selected (${sel.length})')),
            FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF059669)), onPressed: eligible.isEmpty || busy ? null : () => bulk(due, true),
                icon: const Icon(Icons.send, size: 16), label: const Text('Send to All Due Members')),
          ],
          child: ResponsiveTable(
            rows: due, empty: 'No memberships are due for renewal',
            columns: [
              Col('', (d) => Checkbox(value: sel.contains(d['member_id']), onChanged: d['eligible'] != true ? null
                  : (v) => setState(() => v == true ? sel.add(d['member_id']) : sel.remove(d['member_id'])))),
              Col('Member', member),
              Col('Plan', (d) => Text(d['plan_name'])),
              Col('Expiry Date', (d) => Text(fmtDate(d['expiry_date']))),
              Col('Days Remaining', (d) => Text('${d['days_remaining']}', style: TextStyle(fontWeight: FontWeight.bold, color: dayColor(d['days_remaining']))), numeric: true),
              Col('Reminder', (d) => Text(waTypeLabel[d['suggested_type']]!, style: const TextStyle(fontSize: 12))),
              Col('WhatsApp', sendBtns),
              Col('Status', (d) => StatusBadge(d['reminder_status'])),
            ],
            mobileCard: (d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Checkbox(value: sel.contains(d['member_id']), onChanged: d['eligible'] != true ? null
                    : (v) => setState(() => v == true ? sel.add(d['member_id']) : sel.remove(d['member_id']))),
                Expanded(child: member(d)),
                StatusBadge(d['reminder_status']),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 48),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${d['plan_name']} · ${fmtDate(d['expiry_date'])} · ${d['days_remaining']} days', style: TextStyle(fontSize: 12, color: dayColor(d['days_remaining']))),
                  sendBtns(d),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

class _History extends StatefulWidget {
  final int rev;
  final VoidCallback onChanged;
  const _History({required this.rev, required this.onChanged});
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  Map<String, dynamic> f = {'page': 1, 'status': '', 'type': ''};
  Timer? _poll, _deb;
  int tick = 0;
  @override
  void initState() {
    super.initState();
    // Refresh periodically so delivery/read receipts show up.
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => setState(() => tick++));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> retry(int id) async {
    try {
      final r = await api.post('/whatsapp/messages/$id/retry');
      if (mounted) r['status'] == 'failed' ? toast(context, 'Retry failed: ${r['error']}', error: true) : toast(context, 'Message re-sent');
      widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(width: 240, child: TextField(decoration: const InputDecoration(hintText: 'Search member or number', prefixIcon: Icon(Icons.search)),
                onChanged: (v) { _deb?.cancel(); _deb = Timer(const Duration(milliseconds: 300), () => setState(() => f = {...f, 'q': v, 'page': 1})); })),
            SizedBox(width: 160, child: DropdownButtonFormField<String>(value: f['status'], decoration: const InputDecoration(labelText: 'Status'),
                items: [const DropdownMenuItem(value: '', child: Text('All')), for (final s in ['pending', 'sent', 'delivered', 'read', 'failed']) DropdownMenuItem(value: s, child: Text(cap(s)))],
                onChanged: (v) => setState(() => f = {...f, 'status': v, 'page': 1}))),
            SizedBox(width: 230, child: DropdownButtonFormField<String>(value: f['type'], decoration: const InputDecoration(labelText: 'Message type'),
                items: [const DropdownMenuItem(value: '', child: Text('All types')), for (final e in waTypeLabel.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => f = {...f, 'type': v, 'page': 1}))),
          ]),
        ),
        const Divider(height: 1),
        Loader<Map>(
          deps: '$f${widget.rev}$tick',
          load: () async => await api.get('/whatsapp/messages', f),
          builder: (c, d, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ResponsiveTable(
              rows: d['data'] as List, empty: 'No messages yet',
              columns: [
                Col('Member', (w) => w['member_id'] == null ? const Text('Test', style: TextStyle(fontStyle: FontStyle.italic))
                    : InkWell(onTap: () => context.go('/members/${w['member_id']}'), child: Text(w['full_name'] ?? '', style: const TextStyle(color: brand, fontWeight: FontWeight.w600)))),
                Col('Message', (w) => SizedBox(width: 240, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(waTypeLabel[w['message_type']] ?? w['message_type'], style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(w['content'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ]))),
                Col('Sent On', (w) => Text('${fmtDateTime(w['sent_at'] ?? w['created_at'])}\n${w['trigger_source']}${w['sent_by_name'] != null ? ' · ${w['sent_by_name']}' : ''}',
                    style: const TextStyle(fontSize: 12))),
                Col('WhatsApp Number', (w) => Text('+${w['to_number']}')),
                Col('Status', (w) => StatusBadge(w['status'])),
                Col('Provider ID / Failure', (w) => SizedBox(width: 200, child: Text(w['failure_reason'] ?? w['provider_message_id'] ?? '—', maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: w['failure_reason'] != null ? badRed : Colors.black45)))),
                Col('', (w) => w['status'] == 'failed' && w['retried'] != true
                    ? OutlinedButton.icon(onPressed: () => retry(w['id']), icon: const Icon(Icons.replay, size: 16), label: const Text('Retry'))
                    : Text(w['retried'] == true ? 'retried' : '', style: const TextStyle(fontSize: 12, color: Colors.black45))),
              ],
              mobileCard: (w) => Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${w['full_name'] ?? 'Test'} · ${waTypeLabel[w['message_type']] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(fmtDateTime(w['sent_at'] ?? w['created_at']), style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  if (w['failure_reason'] != null) Text(w['failure_reason'], style: const TextStyle(fontSize: 12, color: badRed)),
                ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  StatusBadge(w['status']),
                  if (w['status'] == 'failed' && w['retried'] != true) TextButton(onPressed: () => retry(w['id']), child: const Text('Retry')),
                ]),
              ]),
            ),
            Pager(page: d['page'], pageSize: d['pageSize'], total: d['total'], onPage: (p) => setState(() => f = {...f, 'page': p})),
          ]),
        ),
      ]),
    );
  }
}

class _Templates extends StatefulWidget {
  const _Templates();
  @override
  State<_Templates> createState() => _TemplatesState();
}

class _TemplatesState extends State<_Templates> {
  final ctrls = <String, TextEditingController>{};
  int rev = 0;
  String busy = '';
  static const sample = {'MemberName': 'Rahul Kumar', 'PlanName': '3 Months', 'ExpiryDate': '07-Dec-2026', 'GymName': 'FitZone Gym', 'Amount': '₹2,700', 'ContactNumber': '9876543210'};
  String render(String s) => s.replaceAllMapped(RegExp(r'\{\{\s*(\w+)\s*\}\}'), (m) => sample[m.group(1)] ?? m.group(0)!);

  @override
  Widget build(BuildContext context) {
    return Loader<Map>(
      deps: rev,
      load: () async => await api.get('/whatsapp/templates'),
      builder: (c, d, _) {
        final wide = MediaQuery.sizeOf(context).width >= 800;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Text('Placeholders:'),
              for (final p in d['placeholders']) Chip(label: Text('{{$p}}', style: const TextStyle(fontSize: 12, color: brand)), visualDensity: VisualDensity.compact),
            ]),
          ),
          const SizedBox(height: 12),
          for (final t in d['templates']) ...[
            Builder(builder: (_) {
              final ctrl = ctrls.putIfAbsent(t['type'], () => TextEditingController(text: t['body']));
              final editor = TextField(controller: ctrl, maxLines: 7, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Template'));
              final preview = Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFE5DDD5), borderRadius: BorderRadius.circular(12)),
                child: Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFDCF8C6), borderRadius: BorderRadius.circular(10)),
                    child: Text(render(ctrl.text))),
              );
              return SectionCard(
                title: t['name'],
                actions: [
                  if (t['updated_at'] != null)
                    TextButton.icon(
                      onPressed: () async {
                        if (await confirmDialog(context, title: 'Reset template?', message: 'The template will be restored to the default text.', confirm: 'Reset', danger: true) == null) return;
                        await api.post('/whatsapp/templates/${t['type']}/reset');
                        ctrls.remove(t['type']);
                        if (context.mounted) toast(context, 'Template reset');
                        setState(() => rev++);
                      },
                      icon: const Icon(Icons.undo, size: 16), label: const Text('Reset to default')),
                  FilledButton.icon(
                    onPressed: ctrl.text == t['body'] || busy == t['type'] ? null : () async {
                      setState(() => busy = t['type']);
                      try {
                        await api.put('/whatsapp/templates/${t['type']}', {'body': ctrl.text});
                        if (context.mounted) toast(context, 'Template saved');
                        setState(() => rev++);
                      } on ApiException catch (e) {
                        if (context.mounted) toast(context, e.message, error: true);
                      } finally {
                        setState(() => busy = '');
                      }
                    },
                    icon: const Icon(Icons.save_outlined, size: 16), label: const Text('Save')),
                ],
                child: wide
                    ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: editor), const SizedBox(width: 16), Expanded(child: preview)])
                    : Column(children: [editor, const SizedBox(height: 12), preview]),
              );
            }),
            const SizedBox(height: 12),
          ],
        ]);
      },
    );
  }
}
