import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class PlansScreen extends StatelessWidget {
  const PlansScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final isAdmin = context.watch<AuthState>().isAdmin;
    return Loader<List>(
      load: () async => await api.get('/plans'),
      builder: (c, plans, reload) {
        Future<void> edit([Map<String, dynamic>? p]) async {
          if (await showForm(context, PlanForm(plan: p)) == true) reload();
        }

        Future<void> toggle(Map p) async {
          final next = p['status'] == 'active' ? 'inactive' : 'active';
          if (next == 'inactive' &&
              await confirmDialog(context, title: 'Deactivate ${p['name']}?', danger: true, confirm: 'Deactivate',
                      message: 'The plan will no longer be available for new memberships. Existing memberships are not affected.') == null) return;
          try {
            await api.patch('/plans/${p['id']}/status', {'status': next});
            if (context.mounted) toast(context, 'Plan ${next == 'active' ? 'activated' : 'deactivated'}');
            reload();
          } on ApiException catch (e) {
            if (context.mounted) toast(context, e.message, error: true);
          }
        }

        Future<void> remove(Map p) async {
          if (await confirmDialog(context, title: 'Delete ${p['name']}?', danger: true, confirm: 'Delete',
                  message: 'This permanently deletes the plan. Plans that have been used cannot be deleted — deactivate them instead.') == null) return;
          try {
            await api.delete('/plans/${p['id']}');
            if (context.mounted) toast(context, 'Plan deleted');
            reload();
          } on ApiException catch (e) {
            if (context.mounted) toast(context, e.message, error: true);
          }
        }

        final w = MediaQuery.sizeOf(context).width;
        return PageBody(onRefresh: () async => reload(), children: [
          PageHeader('Gym Plans', subtitle: 'Membership plans offered by your gym',
              actions: [if (isAdmin) FilledButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('Create Plan'))]),
          if (plans.isEmpty) const SectionCard(child: EmptyState('No plans yet')),
          Grid(columns: w >= 1100 ? 3 : w >= 650 ? 2 : 1, children: [
            for (final p in plans)
              Opacity(
                opacity: p['status'] == 'active' ? 1 : .7,
                child: SectionCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p['name'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        Text(durationText(p['duration_value'], p['duration_unit']), style: const TextStyle(color: Colors.black54)),
                      ])),
                      StatusBadge(p['status'] == 'active' ? 'active' : 'inactive'),
                    ]),
                    const SizedBox(height: 10),
                    Text(inr(p['price']), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: brand)),
                    const SizedBox(height: 6),
                    Text(p['description'] ?? 'No description', style: const TextStyle(color: Colors.black54), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const Divider(height: 24),
                    Row(children: [
                      Text('${p['active_members']} active · ${p['total_memberships']} total', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                      const Spacer(),
                      Text('Created ${fmtDate(p['created_at'])}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ]),
                    if (isAdmin)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(spacing: 4, children: [
                          OutlinedButton.icon(onPressed: () => edit(Map<String, dynamic>.from(p)), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Edit')),
                          TextButton.icon(onPressed: () => toggle(p), icon: const Icon(Icons.power_settings_new, size: 16), label: Text(p['status'] == 'active' ? 'Deactivate' : 'Activate')),
                          TextButton.icon(
                            onPressed: p['total_memberships'] > 0 ? null : () => remove(p),
                            icon: const Icon(Icons.delete_outline, size: 16),
                            label: Text(p['total_memberships'] > 0 ? 'In use' : 'Delete'),
                            style: TextButton.styleFrom(foregroundColor: badRed),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ),
          ]),
        ]);
      },
    );
  }
}
