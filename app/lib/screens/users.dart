import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

const roleDesc = {
  'super_admin': 'Full access, including admin users and settings',
  'admin': 'Members, plans, payments, reports, WhatsApp and settings',
  'staff': 'Members and payments; no plans, reports or settings',
};

class UsersScreen extends StatelessWidget {
  const UsersScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final me = context.watch<AuthState>().user!['id'];
    final w = MediaQuery.sizeOf(context).width;
    return Loader<List>(
      load: () async => await api.get('/users'),
      builder: (c, users, reload) {
        Future<void> edit([Map<String, dynamic>? u]) async {
          if (await showForm(context, _UserForm(user: u)) == true) reload();
        }

        Future<void> toggle(Map u) async {
          if (u['is_active'] == true &&
              await confirmDialog(context, title: 'Disable ${u['name']}?', message: 'They will no longer be able to log in.', danger: true, confirm: 'Disable') == null) return;
          try {
            await api.put('/users/${u['id']}', {'is_active': u['is_active'] != true});
            if (context.mounted) toast(context, 'User updated');
            reload();
          } on ApiException catch (e) {
            if (context.mounted) toast(context, e.message, error: true);
          }
        }

        return PageBody(children: [
          PageHeader('Admin Users', subtitle: 'Manage who can access the admin panel',
              actions: [FilledButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('Add User'))]),
          Grid(columns: w >= 800 ? 3 : 1, children: [
            for (final r in roleDesc.entries)
              SectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(roleLabel[r.key]!, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(r.value, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ])),
          ]),
          const SizedBox(height: 12),
          SectionCard(
            padding: EdgeInsets.zero,
            child: ResponsiveTable(
              rows: users,
              columns: [
                Col('Name', (u) => Text('${u['name']}${u['id'] == me ? ' (you)' : ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Col('Email', (u) => Text(u['email'])),
                Col('Role', (u) => Text(roleLabel[u['role']]!)),
                Col('Status', (u) => StatusBadge(u['is_active'] == true ? 'active' : 'inactive')),
                Col('Last Login', (u) => Text(fmtDateTime(u['last_login_at']), style: const TextStyle(fontSize: 12))),
                Col('', (u) => Wrap(spacing: 4, children: [
                      OutlinedButton(onPressed: () => edit(Map<String, dynamic>.from(u)), child: const Text('Edit')),
                      if (u['id'] != me) TextButton(onPressed: () => toggle(u), child: Text(u['is_active'] == true ? 'Disable' : 'Enable',
                          style: TextStyle(color: u['is_active'] == true ? badRed : okGreen))),
                    ])),
              ],
              mobileCard: (u) => Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${u['email']} · ${roleLabel[u['role']]}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ])),
                StatusBadge(u['is_active'] == true ? 'active' : 'inactive'),
                IconButton(tooltip: 'Edit', onPressed: () => edit(Map<String, dynamic>.from(u)), icon: const Icon(Icons.edit_outlined)),
              ]),
            ),
          ),
        ]);
      },
    );
  }
}

class _UserForm extends StatefulWidget {
  final Map<String, dynamic>? user;
  const _UserForm({this.user});
  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> with SubmitMixin {
  late final name = TextEditingController(text: widget.user?['name'] ?? ''), email = TextEditingController(text: widget.user?['email'] ?? '');
  final password = TextEditingController();
  late String role = widget.user?['role'] ?? 'staff';
  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    return FormFrame(
      title: u == null ? 'Add Admin User' : 'Edit ${u['name']}',
      saveLabel: 'Save',
      busy: busy,
      onSave: () async {
        final body = {'name': name.text, 'email': email.text, 'role': role, if (password.text.isNotEmpty) 'password': password.text};
        try {
          await submit(() => u == null ? api.post('/users', body) : api.put('/users/${u['id']}', body), success: u == null ? 'User created' : 'User updated');
          if (mounted) Navigator.pop(context, true);
        } on ApiException catch (_) {}
      },
      children: [
        FieldRow([TextField(controller: name, decoration: deco('Name', required: true, error: errors['name']))]),
        FieldRow([TextField(controller: email, enabled: u == null, keyboardType: TextInputType.emailAddress, decoration: deco('Email', required: true, error: errors['email']))]),
        FieldRow([DropdownButtonFormField<String>(value: role, decoration: deco('Role', required: true, error: errors['role'], helper: roleDesc[role]),
            items: [for (final r in roleLabel.entries) DropdownMenuItem(value: r.key, child: Text(r.value))], onChanged: (v) => setState(() => role = v!))]),
        FieldRow([TextField(controller: password, obscureText: true,
            decoration: deco(u == null ? 'Password' : 'Reset Password (optional)', required: u == null, error: errors['password'], helper: 'At least 8 characters with letters and numbers'))]),
      ],
    );
  }
}
