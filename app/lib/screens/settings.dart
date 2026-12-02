import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/api.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class SettingsScreen extends StatefulWidget {
  final String tab;
  const SettingsScreen({super.key, required this.tab});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Map<String, dynamic>? saved, s;
  Map<String, String> errors = {};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    api.get('/settings').then((r) => setState(() { saved = Map<String, dynamic>.from(r); s = jsonDecode(jsonEncode(r)); }));
  }

  void set(String k, dynamic v) => setState(() => s![k] = v);
  bool get dirty => jsonEncode(s) != jsonEncode(saved);

  Future<void> save() async {
    setState(() { busy = true; errors = {}; });
    try {
      final r = await api.put('/settings', s!);
      setState(() { saved = Map<String, dynamic>.from(r); s = jsonDecode(jsonEncode(r)); });
      if (mounted) toast(context, 'Settings saved');
    } on ApiException catch (e) {
      setState(() => errors = e.details);
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (s == null) return const Center(child: CircularProgressIndicator());
    final tab = widget.tab;
    return Column(children: [
      Expanded(
        child: PageBody(children: [
          const PageHeader('Settings'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'gym', label: Text('Gym Profile')), ButtonSegment(value: 'reminders', label: Text('Expiry Reminders')),
                ButtonSegment(value: 'whatsapp', label: Text('WhatsApp'))],
              selected: {tab},
              onSelectionChanged: (v) => context.go('/settings?tab=${v.first}'),
            ),
          ),
          const SizedBox(height: 12),
          if (tab == 'gym') _gym(),
          if (tab == 'reminders') _reminders(),
          if (tab == 'whatsapp') _WhatsAppSettings(s: s!, set: set, errors: errors),
        ]),
      ),
      Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: SafeArea(top: false, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: dirty ? () => setState(() => s = jsonDecode(jsonEncode(saved))) : null, child: const Text('Discard')),
          const SizedBox(width: 8),
          FilledButton(onPressed: dirty && !busy ? save : null, child: const Text('Save Settings')),
        ])),
      ),
    ]);
  }

  Widget _gym() => SectionCard(title: 'Gym Profile', child: Column(children: [
        FieldRow([
          TextFormField(initialValue: s!['gym_name'], onChanged: (v) => set('gym_name', v), decoration: deco('Gym Name', required: true, error: errors['gym_name'], helper: 'Used in WhatsApp messages as {{GymName}}')),
          TextFormField(initialValue: s!['gym_contact'], onChanged: (v) => set('gym_contact', v), decoration: deco('Contact Number', required: true, error: errors['gym_contact'], helper: '{{ContactNumber}}')),
        ]),
        FieldRow([TextFormField(initialValue: s!['gym_address'], maxLines: 2, onChanged: (v) => set('gym_address', v), decoration: deco('Address'))]),
      ]));

  Widget _reminders() {
    final list = (s!['expiry_reminders'] as List);
    return Column(children: [
      SectionCard(title: 'Expiring Soon', child: SizedBox(width: 320, child: TextFormField(
        initialValue: '${s!['expiring_soon_days']}', keyboardType: TextInputType.number, onChanged: (v) => set('expiring_soon_days', v),
        decoration: deco("Treat plans as 'Expiring Soon' within (days)", error: errors['expiring_soon_days']),
      ))),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Admin Expiry Notifications',
        actions: [OutlinedButton.icon(onPressed: () => set('expiry_reminders', [...list, {'days': 14, 'enabled': true}]), icon: const Icon(Icons.add, size: 16), label: const Text('Add reminder'))],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Notifications are generated automatically once per membership and reminder — never duplicated.', style: TextStyle(color: Colors.black54)),
          for (var i = 0; i < list.length; i++)
            Row(children: [
              Expanded(child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: list[i]['enabled'] == true,
                title: Text('${list[i]['days']}' == '0' ? 'On expiry date' : '${list[i]['days']} day${'${list[i]['days']}' == '1' ? '' : 's'} before expiry'),
                onChanged: (v) => setState(() => list[i]['enabled'] = v),
              )),
              SizedBox(width: 70, child: TextFormField(key: ValueKey('rem$i${list.length}'), initialValue: '${list[i]['days']}', keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Days'), onChanged: (v) => setState(() => list[i]['days'] = v))),
              IconButton(tooltip: 'Remove reminder', onPressed: () => setState(() => list.removeAt(i)), icon: const Icon(Icons.delete_outline)),
            ]),
          if (errors['expiry_reminders'] != null) Text(errors['expiry_reminders']!, style: const TextStyle(color: badRed, fontSize: 12)),
          const Divider(),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: s!['expired_notification_enabled'], onChanged: (v) => set('expired_notification_enabled', v),
              title: const Text('Membership expired notification'), subtitle: const Text("Sent the day after the plan's expiry date")),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: s!['payment_pending_notifications'], onChanged: (v) => set('payment_pending_notifications', v),
              title: const Text('Payment pending notifications')),
        ]),
      ),
    ]);
  }
}

class _WhatsAppSettings extends StatefulWidget {
  final Map<String, dynamic> s;
  final void Function(String, dynamic) set;
  final Map<String, String> errors;
  const _WhatsAppSettings({required this.s, required this.set, required this.errors});
  @override
  State<_WhatsAppSettings> createState() => _WhatsAppSettingsState();
}

class _WhatsAppSettingsState extends State<_WhatsAppSettings> {
  final to = TextEditingController(), body = TextEditingController();
  bool busy = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final types = const {'before_7': '7 days before expiry', 'before_3': '3 days before expiry', 'before_1': '1 day before expiry', 'expiry_day': 'Expiry day', 'after_expiry': 'After expiry'};
    return Column(children: [
      SectionCard(
        title: 'WhatsApp Provider',
        child: Loader<Map>(
          load: () async => await api.get('/whatsapp/provider'),
          builder: (c, info, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
              child: const Row(children: [
                Icon(Icons.verified_user_outlined, color: okGreen, size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('API credentials are stored only on the server (environment variables) and are never sent to this app. '
                    'All WhatsApp API calls are made by the backend through the official WhatsApp Business API.', style: TextStyle(fontSize: 12))),
              ]),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: (s['whatsapp_provider'] as String).isEmpty ? info['active'] : s['whatsapp_provider'],
              decoration: deco('Active provider'),
              items: [for (final p in info['providers']) DropdownMenuItem(value: p['name'] as String, child: Text('${p['label']}${p['configured'] == true ? '' : ' — not configured'}'))],
              onChanged: (v) => widget.set('whatsapp_provider', v),
            ),
            const SizedBox(height: 8),
            for (final p in info['providers'])
              ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: Icon(p['configured'] == true ? Icons.check_circle : Icons.cancel_outlined, color: p['configured'] == true ? okGreen : Colors.black26),
                title: Text(p['label']),
                subtitle: p['configured'] == true ? null : Text('Set ${(p['missing'] as List).join(', ')} on the server'),
              ),
            SelectableText('Delivery webhooks — Meta: ${info['webhooks']['meta']}\nTwilio: ${info['webhooks']['twilio']}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Automatic Renewal Reminders',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SwitchListTile(contentPadding: EdgeInsets.zero, value: s['whatsapp_auto_enabled'], onChanged: (v) => widget.set('whatsapp_auto_enabled', v),
              title: const Text('Enable Automatic WhatsApp Renewal Reminders', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Checked hourly. Each reminder is sent at most once per membership.')),
          for (final t in types.entries)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero, dense: true,
                value: s['whatsapp_auto_types'][t.key] == true,
                onChanged: s['whatsapp_auto_enabled'] == true ? (v) => widget.set('whatsapp_auto_types', {...s['whatsapp_auto_types'], t.key: v}) : null,
                title: Text(t.value),
              ),
            ),
          const SizedBox(height: 8),
          FieldRow([
            TextFormField(initialValue: '${s['whatsapp_after_expiry_days']}', keyboardType: TextInputType.number, onChanged: (v) => widget.set('whatsapp_after_expiry_days', v),
                decoration: deco("Send 'after expiry' message N days after expiry", error: widget.errors['whatsapp_after_expiry_days'])),
            TextFormField(initialValue: '${s['whatsapp_due_window_days']}', keyboardType: TextInputType.number, onChanged: (v) => widget.set('whatsapp_due_window_days', v),
                decoration: deco('Show expired members for renewal (days)', error: widget.errors['whatsapp_due_window_days'])),
          ]),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: s['whatsapp_require_opt_in'], onChanged: (v) => widget.set('whatsapp_require_opt_in', v),
              title: const Text('Require member WhatsApp consent (opt-in)'),
              subtitle: const Text('Recommended. WhatsApp Business policy requires opt-in before business-initiated messages.')),
        ]),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Send Test Message',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldRow([
            TextField(controller: to, keyboardType: TextInputType.phone, decoration: deco('WhatsApp number', hint: '+91 98765 43210')),
            TextField(controller: body, decoration: deco('Message (optional)', hint: 'Test message from admin panel')),
          ]),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: busy ? null : () async {
                setState(() => busy = true);
                try {
                  final r = await api.post('/whatsapp/test', {'to': to.text, 'body': body.text});
                  if (context.mounted) r['status'] == 'failed' ? toast(context, 'Test failed: ${r['error']}', error: true) : toast(context, 'Test message sent');
                } on ApiException catch (e) {
                  if (context.mounted) toast(context, e.message, error: true);
                } finally {
                  setState(() => busy = false);
                }
              },
              icon: const Icon(Icons.send),
              label: const Text('Send Test'),
            ),
          ),
        ]),
      ),
    ]);
  }
}
