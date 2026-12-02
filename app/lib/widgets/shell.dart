import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import 'common.dart';

/// Bumped after actions that may create notifications, so the bell refreshes.
final notificationsChanged = ValueNotifier<int>(0);
void bumpNotifications() => notificationsChanged.value++;

class NavItem {
  final String path, label;
  final IconData icon;
  final List<String>? roles;
  const NavItem(this.path, this.label, this.icon, [this.roles]);
}

const navItems = [
  NavItem('/', 'Dashboard', Icons.dashboard_outlined),
  NavItem('/members', 'Members', Icons.people_outline),
  NavItem('/plans', 'Gym Plans', Icons.assignment_outlined),
  NavItem('/payments', 'Payments', Icons.payments_outlined),
  NavItem('/expiry', 'Expiry Management', Icons.event_busy_outlined),
  NavItem('/notifications', 'Notifications', Icons.notifications_none),
  NavItem('/whatsapp', 'WhatsApp Renewals', Icons.chat_outlined),
  NavItem('/reports', 'Reports', Icons.bar_chart, ['super_admin', 'admin']),
  NavItem('/audit', 'Audit Log', Icons.history, ['super_admin', 'admin']),
  NavItem('/users', 'Admin Users', Icons.admin_panel_settings_outlined, ['super_admin']),
  NavItem('/settings', 'Settings', Icons.settings_outlined, ['super_admin', 'admin']),
];

class AppShell extends StatelessWidget {
  final Widget child;
  final String location;
  const AppShell({super.key, required this.child, required this.location});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final items = navItems.where((n) => n.roles == null || auth.can(n.roles!)).toList();
    bool sel(NavItem n) => n.path == '/' ? location == '/' : location.startsWith(n.path);

    Widget nav({bool drawer = false}) => Container(
          width: 248,
          color: const Color(0xFF0F172A),
          child: SafeArea(
            right: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
                child: Row(children: [
                  Container(padding: const EdgeInsets.all(7), decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(10)),
                      child: const Icon(Icons.fitness_center, color: Colors.white, size: 20)),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Gym Admin', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    Text(roleLabel[auth.role] ?? '', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                  ]),
                ]),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                  for (final n in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: ListTile(
                        dense: true,
                        selected: sel(n),
                        selectedTileColor: brand,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        leading: Icon(n.icon, color: sel(n) ? Colors.white : Colors.white70, size: 20),
                        title: Text(n.label, style: TextStyle(color: sel(n) ? Colors.white : Colors.white70, fontWeight: FontWeight.w500)),
                        onTap: () {
                          if (drawer) Navigator.pop(context);
                          context.go(n.path);
                        },
                      ),
                    ),
                ]),
              ),
            ]),
          ),
        );

    final wide = isWide(context);
    return Scaffold(
      drawer: wide ? null : Drawer(width: 260, child: nav(drawer: true)),
      appBar: AppBar(
        automaticallyImplyLeading: !wide,
        titleSpacing: wide ? 16 : 0,
        title: const GlobalSearch(),
        actions: const [NotificationBell(), UserMenu(), SizedBox(width: 8)],
      ),
      body: Row(children: [
        if (wide) nav(),
        Expanded(child: child),
      ]),
    );
  }
}

/// Scrollable page body with a max width.
class PageBody extends StatelessWidget {
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  const PageBody({super.key, required this.children, this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: EdgeInsets.symmetric(horizontal: isPhone(context) ? 12 : 24, vertical: 20),
      children: [Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1280), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)))],
    );
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

class GlobalSearch extends StatelessWidget {
  const GlobalSearch({super.key});
  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: SizedBox(
        height: 40,
        child: SearchAnchor(
          viewHintText: 'Search name, phone, member ID, email',
          builder: (c, ctrl) => TextField(
            readOnly: true,
            onTap: ctrl.openView,
            decoration: InputDecoration(
              hintText: isPhone(context) ? 'Search members' : 'Search name, phone, member ID, email…',
              prefixIcon: const Icon(Icons.search, size: 20),
              isDense: true,
              filled: true,
              fillColor: const Color(0xFFF1F5F9),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
          ),
          suggestionsBuilder: (c, ctrl) async {
            final q = ctrl.text.trim();
            if (q.length < 2) return [const ListTile(title: Text('Type at least 2 characters'))];
            try {
              final r = await api.get('/search', {'q': q});
              final ms = (r['members'] as List);
              if (ms.isEmpty) return [const ListTile(title: Text('No members found'))];
              return ms.map((m) => ListTile(
                    leading: MemberAvatar(id: m['id'], name: m['full_name']),
                    title: Text(m['full_name']),
                    subtitle: Text('${m['member_code']} · ${m['phone']}${m['plan_name'] != null ? ' · ${m['plan_name']} (${fmtDate(m['expiry_date'])})' : ''}'),
                    onTap: () {
                      ctrl.closeView('');
                      context.go('/members/${m['id']}');
                    },
                  ));
            } catch (e) {
              return [ListTile(title: Text(e.toString()))];
            }
          },
        ),
      ),
    );
  }
}

class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});
  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int unread = 0;
  List latest = [];
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 60), (_) => _load());
    notificationsChanged.addListener(_load);
  }

  @override
  void dispose() {
    _t?.cancel();
    notificationsChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await api.get('/notifications/summary');
      if (mounted) setState(() { unread = r['unread']; latest = r['latest']; });
    } catch (_) {}
  }

  void _open() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .75),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: Text('🔔 $unread Notification${unread == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: unread > 0
                  ? TextButton(onPressed: () async { await api.post('/notifications/read-all'); Navigator.pop(c); _load(); }, child: const Text('Mark all as read'))
                  : null,
            ),
            const Divider(height: 1),
            Flexible(
              child: latest.isEmpty
                  ? const Padding(padding: EdgeInsets.all(24), child: Text("You're all caught up 🎉"))
                  : ListView(shrinkWrap: true, children: [
                      for (var i = 0; i < latest.length; i++)
                        ListTile(
                          leading: Text('${i + 1}.', style: const TextStyle(color: Colors.black45)),
                          title: Text(latest[i]['title']),
                          subtitle: Text(latest[i]['message']),
                          trailing: IconButton(tooltip: 'Mark as read', icon: const Icon(Icons.check),
                              onPressed: () async { await api.post('/notifications/${latest[i]['id']}/read'); Navigator.pop(c); _load(); }),
                          onTap: () async {
                            await api.post('/notifications/${latest[i]['id']}/read');
                            Navigator.pop(c);
                            _load();
                            if (latest[i]['member_id'] != null) context.go('/members/${latest[i]['member_id']}');
                          },
                        ),
                    ]),
            ),
            TextButton(onPressed: () { Navigator.pop(c); context.go('/notifications'); }, child: const Text('View all notifications')),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '$unread unread notifications',
        onPressed: _open,
        icon: Badge(isLabelVisible: unread > 0, label: Text(unread > 99 ? '99+' : '$unread'), child: const Icon(Icons.notifications_none)),
      );
}

class UserMenu extends StatelessWidget {
  const UserMenu({super.key});
  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    return PopupMenuButton<String>(
      tooltip: 'Account',
      icon: const Icon(Icons.account_circle_outlined),
      onSelected: (v) => v == 'logout' ? auth.logout() : context.go('/profile'),
      itemBuilder: (_) => [
        PopupMenuItem(enabled: false, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(auth.user?['name'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black87)),
          Text(auth.user?['email'] ?? '', style: const TextStyle(fontSize: 12)),
          Text(roleLabel[auth.role] ?? '', style: const TextStyle(fontSize: 12, color: brand)),
        ])),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'profile', child: Text('My profile & password')),
        const PopupMenuItem(value: 'logout', child: Text('Log out', style: TextStyle(color: badRed))),
      ],
    );
  }
}
