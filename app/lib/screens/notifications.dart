import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/shell.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Map<String, dynamic> f = {'page': 1, 'unread': '', 'type': ''};
  int rev = 0;

  (String, IconData, Color) info(String t) {
    switch (t) {
      case 'expired': return ('Membership expired', Icons.cancel_outlined, badRed);
      case 'expiry_day': return ('Expires today', Icons.warning_amber_rounded, badRed);
      case 'payment_pending': return ('Payment pending', Icons.payments_outlined, Colors.orange);
      case 'payment_received': return ('Payment received', Icons.payments_outlined, okGreen);
      case 'member_added': return ('New member added', Icons.person_add_alt, brand);
      case 'whatsapp_failed': return ('WhatsApp failed', Icons.chat_outlined, badRed);
    }
    if (t.startsWith('reminder_')) return ('Expiry reminder (${t.split('_')[1]} days before)', Icons.notifications_active_outlined, warnAmber);
    return (t, Icons.notifications_none, Colors.grey);
  }

  Future<void> act(String path) async {
    await api.post(path);
    bumpNotifications();
    setState(() => rev++);
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AuthState>().isAdmin;
    return PageBody(children: [
      PageHeader('Notification Center', actions: [
        if (isAdmin)
          OutlinedButton.icon(
            onPressed: () async {
              final r = await api.post('/notifications/run-checks');
              if (context.mounted) toast(context, 'Checks complete: ${r?['notifications'] ?? 0} new notification(s)');
              bumpNotifications();
              setState(() => rev++);
            },
            icon: const Icon(Icons.play_arrow),
            label: const Text('Run expiry checks now'),
          ),
        OutlinedButton.icon(onPressed: () => act('/notifications/read-all'), icon: const Icon(Icons.done_all), label: const Text('Mark all as read')),
      ]),
      SectionCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 160, child: DropdownButtonFormField<String>(value: f['unread'], decoration: const InputDecoration(labelText: 'Show'),
                  items: const [DropdownMenuItem(value: '', child: Text('All')), DropdownMenuItem(value: '1', child: Text('Unread only'))],
                  onChanged: (v) => setState(() => f = {...f, 'unread': v, 'page': 1}))),
              SizedBox(width: 230, child: DropdownButtonFormField<String>(value: f['type'], decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(value: '', child: Text('All types')), DropdownMenuItem(value: 'expiry', child: Text('Expiry & reminders')),
                    DropdownMenuItem(value: 'expired', child: Text('Membership expired')), DropdownMenuItem(value: 'payment_pending', child: Text('Payment pending')),
                    DropdownMenuItem(value: 'payment_received', child: Text('Payment received')), DropdownMenuItem(value: 'member_added', child: Text('New member added')),
                    DropdownMenuItem(value: 'whatsapp_failed', child: Text('WhatsApp failed')),
                  ],
                  onChanged: (v) => setState(() => f = {...f, 'type': v, 'page': 1}))),
              TextButton.icon(onPressed: () => context.go('/whatsapp'), icon: const Icon(Icons.chat_outlined, color: Color(0xFF16A34A)),
                  label: const Text('WhatsApp Renewal Messages →', style: TextStyle(color: Color(0xFF15803D)))),
            ]),
          ),
          const Divider(height: 1),
          Loader<Map>(
            deps: '$f$rev',
            load: () async => await api.get('/notifications', f),
            builder: (c, d, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if ((d['data'] as List).isEmpty) const EmptyState('No notifications'),
              for (final n in d['data'] as List) ...[
                Container(
                  color: n['is_read'] == true ? null : const Color(0xFFF5F7FF),
                  child: ListTile(
                    leading: Builder(builder: (_) {
                      final i = info(n['type']);
                      return CircleAvatar(backgroundColor: i.$3.withValues(alpha: .1), child: Icon(i.$2, color: i.$3, size: 20));
                    }),
                    title: Text(n['title'], style: TextStyle(fontWeight: n['is_read'] == true ? FontWeight.w500 : FontWeight.bold)),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(n['message']),
                      const SizedBox(height: 2),
                      Text('${info(n['type']).$1} · ${fmtDate(n['notify_date'])}${n['full_name'] != null ? ' · ${n['full_name']}' : ''}',
                          style: const TextStyle(fontSize: 12, color: Colors.black45)),
                    ]),
                    isThreeLine: true,
                    onTap: n['member_id'] == null ? null : () { act('/notifications/${n['id']}/read'); context.go('/members/${n['member_id']}'); },
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      StatusBadge(n['is_read'] == true ? 'inactive' : 'sent', label: n['is_read'] == true ? 'Read' : 'Unread'),
                      InkWell(
                        onTap: () => act('/notifications/${n['id']}/${n['is_read'] == true ? 'unread' : 'read'}'),
                        child: Padding(padding: const EdgeInsets.only(top: 4),
                            child: Text('Mark as ${n['is_read'] == true ? 'unread' : 'read'}', style: const TextStyle(fontSize: 12, color: brand))),
                      ),
                    ]),
                  ),
                ),
                const Divider(height: 1),
              ],
              Pager(page: d['page'], pageSize: d['pageSize'], total: d['total'], onPage: (p) => setState(() => f = {...f, 'page': p})),
            ]),
          ),
        ]),
      ),
    ]);
  }
}
