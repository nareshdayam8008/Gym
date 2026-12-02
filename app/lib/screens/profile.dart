import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final auth = context.read<AuthState>();
  late final name = TextEditingController(text: auth.user?['name']), email = TextEditingController(text: auth.user?['email']),
      phone = TextEditingController(text: auth.user?['phone'] ?? '');
  final cur = TextEditingController(), nw = TextEditingController(), conf = TextEditingController();
  Map<String, String> errors = {};
  String busy = '';

  Future<void> run(String key, Future<void> Function() fn, String ok) async {
    setState(() { busy = key; errors = {}; });
    try {
      await fn();
      if (mounted) toast(context, ok);
    } on ApiException catch (e) {
      setState(() => errors = e.details);
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageBody(children: [
      PageHeader('My Profile', subtitle: 'Role: ${roleLabel[auth.role]}'),
      SectionCard(title: 'Profile', child: Column(children: [
        FieldRow([
          TextField(controller: name, decoration: deco('Name', error: errors['name'])),
          TextField(controller: email, decoration: deco('Email', error: errors['email'])),
          TextField(controller: phone, decoration: deco('Phone', error: errors['phone'])),
        ]),
        Align(alignment: Alignment.centerRight, child: FilledButton(
          onPressed: busy.isNotEmpty ? null : () => run('p', () async {
            await api.put('/auth/me', {'name': name.text, 'email': email.text, 'phone': phone.text});
            await auth.refresh();
          }, 'Profile updated'),
          child: const Text('Save Profile'),
        )),
      ])),
      const SizedBox(height: 16),
      SectionCard(title: 'Change Password', child: Column(children: [
        FieldRow([
          TextField(controller: cur, obscureText: true, decoration: deco('Current Password', error: errors['currentPassword'])),
          TextField(controller: nw, obscureText: true, decoration: deco('New Password', error: errors['newPassword'])),
          TextField(controller: conf, obscureText: true, decoration: deco('Confirm New Password', error: errors['confirm'])),
        ]),
        Align(alignment: Alignment.centerRight, child: FilledButton(
          onPressed: busy.isNotEmpty ? null : () {
            if (nw.text != conf.text) return setState(() => errors = {'confirm': 'Passwords do not match'});
            run('pw', () async {
              await api.post('/auth/change-password', {'currentPassword': cur.text, 'newPassword': nw.text});
              cur.clear(); nw.clear(); conf.clear();
            }, 'Password changed');
          },
          child: const Text('Change Password'),
        )),
      ])),
      const SizedBox(height: 16),
      if (!Api.needsServerUrl) const SizedBox.shrink() else SectionCard(title: 'Server', child: Text('Connected to ${api.baseUrl}')),
    ]);
  }
}
