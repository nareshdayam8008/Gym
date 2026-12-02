import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import '../widgets/common.dart';
import '../widgets/forms.dart';
import '../widgets/shell.dart';

class MemberProfileScreen extends StatelessWidget {
  final int id;
  const MemberProfileScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context) => Loader<Map<String, dynamic>>(
        deps: id,
        load: () async => Map<String, dynamic>.from(await api.get('/members/$id')),
        builder: (c, d, reload) => _Profile(d: d, reload: reload),
      );
}

class _Profile extends StatefulWidget {
  final Map<String, dynamic> d;
  final VoidCallback reload;
  const _Profile({required this.d, required this.reload});
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  int tab = 0;

  Future<void> open(Widget f) async {
    final r = await showForm(context, f);
    if (r != null && r != false) widget.reload();
  }

  Future<void> changeStatus(String status) async {
    final m = widget.d['member'];
    final verb = status == 'active' ? 'Activate' : status == 'inactive' ? 'Deactivate' : 'Suspend';
    final reason = await confirmDialog(context, title: '$verb ${m['full_name']}?', danger: status != 'active', confirm: verb, requireReason: status != 'active',
        message: status == 'active' ? 'The member will be able to receive plans and reminders again.' : 'The member will be excluded from reminders. All history is kept.');
    if (reason == null) return;
    try {
      await api.patch('/members/${m['id']}/status', {'status': status, 'reason': reason});
      if (mounted) toast(context, 'Member ${verb.toLowerCase()}d');
      widget.reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  Future<void> cancelMembership(Map ms) async {
    final reason = await confirmDialog(context, title: 'Cancel membership?', danger: true, requireReason: true, confirm: 'Cancel membership',
        message: '${ms['plan_name']} (${fmtDate(ms['start_date'])} – ${fmtDate(ms['expiry_date'])}) will be marked cancelled. It stays in history and payments are not deleted.');
    if (reason == null) return;
    try {
      await api.post('/memberships/${ms['id']}/cancel', {'reason': reason});
      if (mounted) toast(context, 'Membership cancelled');
      widget.reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    }
  }

  Future<void> adjustExpiry(Map ms) async {
    final r = await showForm(context, _AdjustExpiryForm(ms: ms));
    if (r == true) widget.reload();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final m = d['member'] as Map<String, dynamic>;
    final cur = d['current'];
    final sum = d['summary'];
    final memberships = d['memberships'] as List, payments = d['payments'] as List, wa = d['whatsapp'] as List;
    final isAdmin = context.watch<AuthState>().isAdmin;
    final active = m['status'] == 'active';
    final w = MediaQuery.sizeOf(context).width;

    return PageBody(onRefresh: () async => widget.reload(), children: [
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => context.go('/members'), icon: const Icon(Icons.arrow_back, size: 18), label: const Text('Members'))),
      SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            MemberAvatar(id: m['id'], name: m['full_name'], photo: m['photo_path'], radius: 38),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(m['full_name'], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                StatusBadge(m['state']),
              ]),
              Text('${m['member_code']} · Joined ${fmtDate(m['joining_date'])}', style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 4),
              Wrap(spacing: 14, children: [
                InkWell(onTap: () => launchUrl(Uri.parse('tel:${m['phone']}')),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.call_outlined, size: 16), const SizedBox(width: 4), Text(m['phone'])])),
                if (m['email'] != null)
                  InkWell(onTap: () => launchUrl(Uri.parse('mailto:${m['email']}')),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.mail_outline, size: 16), const SizedBox(width: 4), Text(m['email'])])),
              ]),
            ])),
          ]),
          const Divider(height: 28),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: active ? () => open(AssignPlanForm(member: m, renew: memberships.isNotEmpty)) : null,
              icon: const Icon(Icons.autorenew),
              label: Text(memberships.isNotEmpty ? 'Renew Membership' : 'Assign Plan'),
            ),
            OutlinedButton.icon(onPressed: () => open(PaymentForm(member: m)), icon: const Icon(Icons.payments_outlined), label: const Text('Add Payment')),
            OutlinedButton.icon(onPressed: () => open(WhatsAppSendForm(memberId: m['id'])), icon: const Icon(Icons.chat_outlined), label: const Text('WhatsApp')),
            OutlinedButton.icon(onPressed: () => open(MemberForm(member: m)), icon: const Icon(Icons.edit_outlined), label: const Text('Edit')),
            active
                ? TextButton.icon(onPressed: () => changeStatus('inactive'), icon: const Icon(Icons.block, color: badRed), label: const Text('Deactivate', style: TextStyle(color: badRed)))
                : TextButton.icon(onPressed: () => changeStatus('active'), icon: const Icon(Icons.check_circle_outline, color: okGreen), label: const Text('Activate', style: TextStyle(color: okGreen))),
            if (isAdmin && active) TextButton(onPressed: () => changeStatus('suspended'), child: const Text('Suspend', style: TextStyle(color: Color(0xFF7E22CE)))),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      Grid(columns: w >= 1100 ? 3 : w >= 700 ? 2 : 1, children: [
        SectionCard(
          title: 'Current Membership',
          actions: [if (cur != null && isAdmin && cur['is_cancelled'] != true) TextButton.icon(onPressed: () => adjustExpiry(cur), icon: const Icon(Icons.edit_calendar, size: 16), label: const Text('Adjust expiry'))],
          child: cur == null
              ? EmptyState('No plan assigned', action: FilledButton(onPressed: active ? () => open(AssignPlanForm(member: m)) : null, child: const Text('Assign Plan')))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [Expanded(child: Text(cur['plan_name'], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))), StatusBadge(cur['state'])]),
                  const SizedBox(height: 12),
                  Grid(columns: 2, children: [
                    KV('Start Date', Text(fmtDate(cur['start_date']))),
                    KV('Expiry Date', Text(fmtDate(cur['expiry_date']))),
                    KV('Remaining', Text(daysText(cur['days_remaining']),
                        style: TextStyle(color: cur['days_remaining'] < 0 ? badRed : cur['days_remaining'] <= 7 ? const Color(0xFFB45309) : null))),
                    KV('Amount', Text(inr(cur['final_amount']))),
                  ]),
                  if ((cur['due'] as num) > 0)
                    Container(margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(8)),
                        child: Text('Balance due: ${inr(cur['due'])}', style: const TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600))),
                ]),
        ),
        SectionCard(
          title: 'Payment Information',
          child: Column(children: [
            Row(children: [
              Expanded(child: _money('Total Paid', sum['total_paid'], const Color(0xFFECFDF5), const Color(0xFF047857))),
              const SizedBox(width: 10),
              Expanded(child: _money('Pending Amount', sum['pending'], const Color(0xFFFFF7ED), const Color(0xFFC2410C))),
            ]),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
              child: KV('Last Payment', Text(sum['last_payment'] == null ? '—'
                  : '${inr(sum['last_payment']['amount_paid'])} on ${fmtDate(sum['last_payment']['payment_date'])} via ${methodLabel[sum['last_payment']['payment_method']] ?? '—'}')),
            ),
          ]),
        ),
        SectionCard(
          title: 'Personal Information',
          child: Grid(columns: 2, children: [
            KV('Gender', Text(m['gender'] == null ? '—' : cap(m['gender']))),
            KV('Date of Birth', Text(fmtDate(m['date_of_birth']))),
            KV('WhatsApp', Wrap(spacing: 6, runSpacing: 4, children: [
              Text(m['whatsapp_number'] ?? m['phone']),
              m['whatsapp_opt_in'] == true ? const StatusBadge('active', label: 'Opted in') : const StatusBadge('inactive', label: 'No consent'),
            ])),
            KV('Address', Text(m['address'] ?? '—')),
            KV('Emergency Contact', Text(m['emergency_contact_name'] == null ? '—' : '${m['emergency_contact_name']} · ${m['emergency_contact_phone'] ?? ''}')),
            KV('Notes', Text(m['notes'] ?? '—')),
          ]),
        ),
      ]),
      const SizedBox(height: 16),
      SectionCard(
        padding: EdgeInsets.zero,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(value: 0, label: Text('Payment History (${payments.length})')),
                ButtonSegment(value: 1, label: Text('Membership History (${memberships.length})')),
                ButtonSegment(value: 2, label: Text('WhatsApp (${wa.length})')),
              ],
              selected: {tab},
              onSelectionChanged: (s) => setState(() => tab = s.first),
            ),
          ),
          const Divider(height: 1),
          if (tab == 0)
            ResponsiveTable(
              rows: payments, empty: 'No payments yet',
              onTap: (p) => open(EditPaymentForm(payment: {...p, 'full_name': m['full_name']})),
              columns: [
                Col('Date', (p) => Text(fmtDate(p['payment_date']))),
                Col('Payment ID', (p) => Text(p['payment_code'], style: const TextStyle(fontSize: 12, color: Colors.black54))),
                Col('Plan', (p) => Text(p['plan_name'] ?? 'Other')),
                Col('Amount', (p) => Text(inr(p['final_amount'])), numeric: true),
                Col('Paid', (p) => Text(inr(p['amount_paid'])), numeric: true),
                Col('Method', (p) => Text(methodLabel[p['payment_method']] ?? '—')),
                Col('Reference', (p) => Text(p['transaction_ref'] ?? '—', style: const TextStyle(fontSize: 12))),
                Col('Status', (p) => StatusBadge(p['status'])),
              ],
              mobileCard: (p) => Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${fmtDate(p['payment_date'])} · ${p['plan_name'] ?? 'Other'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text('${inr(p['amount_paid'])} of ${inr(p['final_amount'])} · ${methodLabel[p['payment_method']] ?? '—'}', style: const TextStyle(fontSize: 12, color: Colors.black54)),
                ])),
                StatusBadge(p['status']),
              ]),
            ),
          if (tab == 1)
            ResponsiveTable(
              rows: memberships, empty: 'No memberships yet',
              columns: [
                Col('Plan', (ms) => Text('${ms['plan_name']}${ms['is_renewal'] == true ? ' (renewal)' : ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
                Col('Start', (ms) => Text(fmtDate(ms['start_date']))),
                Col('Expiry', (ms) => Text('${fmtDate(ms['expiry_date'])}${ms['expiry_overridden'] == true ? ' ✎' : ''}')),
                Col('Amount', (ms) => Text(inr(ms['final_amount'])), numeric: true),
                Col('Due', (ms) => Text((ms['due'] as num) > 0 ? inr(ms['due']) : '—', style: TextStyle(color: (ms['due'] as num) > 0 ? const Color(0xFFC2410C) : null)), numeric: true),
                Col('Status', (ms) => StatusBadge(ms['state'])),
                Col('', (ms) => _msActions(ms, isAdmin, m)),
              ],
              mobileCard: (ms) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(ms['plan_name'], style: const TextStyle(fontWeight: FontWeight.w600))),
                  StatusBadge(ms['state']),
                ]),
                Text('${fmtDate(ms['start_date'])} – ${fmtDate(ms['expiry_date'])} · ${inr(ms['final_amount'])}${(ms['due'] as num) > 0 ? ' · Due ${inr(ms['due'])}' : ''}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54)),
                _msActions(ms, isAdmin, m),
              ]),
            ),
          if (tab == 2)
            ResponsiveTable(
              rows: wa, empty: 'No WhatsApp messages sent',
              columns: [
                Col('Message', (w) => SizedBox(width: 280, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(waTypeLabel[w['message_type']] ?? w['message_type'], style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(w['content'], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
                    ]))),
                Col('Sent On', (w) => Text(fmtDateTime(w['sent_at'] ?? w['created_at']))),
                Col('Number', (w) => Text('+${w['to_number']}')),
                Col('Status', (w) => StatusBadge(w['status'])),
                Col('Details', (w) => Text(w['failure_reason'] ?? '', style: const TextStyle(color: badRed, fontSize: 12))),
              ],
              mobileCard: (w) => Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(waTypeLabel[w['message_type']] ?? w['message_type'], style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(fmtDateTime(w['sent_at'] ?? w['created_at']), style: const TextStyle(fontSize: 12, color: Colors.black54)),
                  if (w['failure_reason'] != null) Text(w['failure_reason'], style: const TextStyle(fontSize: 12, color: badRed)),
                ])),
                StatusBadge(w['status']),
              ]),
            ),
        ]),
      ),
    ]);
  }

  Widget _msActions(Map ms, bool isAdmin, Map m) => Wrap(spacing: 4, children: [
        if ((ms['due'] as num) > 0)
          TextButton(onPressed: () => open(PaymentForm(member: Map<String, dynamic>.from(m), membership: {'id': ms['id'], 'due': ms['due']})), child: const Text('Pay')),
        if (isAdmin && ms['is_cancelled'] != true) TextButton(onPressed: () => cancelMembership(ms), child: const Text('Cancel', style: TextStyle(color: badRed))),
      ]);

  Widget _money(String l, dynamic v, Color bg, Color fg) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: TextStyle(fontSize: 12, color: fg)),
          FittedBox(child: Text(inr(v), style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: fg))),
        ]),
      );
}

class _AdjustExpiryForm extends StatefulWidget {
  final Map ms;
  const _AdjustExpiryForm({required this.ms});
  @override
  State<_AdjustExpiryForm> createState() => _AdjustExpiryFormState();
}

class _AdjustExpiryFormState extends State<_AdjustExpiryForm> with SubmitMixin {
  late String? date = widget.ms['expiry_date'];
  final reason = TextEditingController();
  @override
  Widget build(BuildContext context) => FormFrame(
        title: 'Adjust Expiry Date',
        saveLabel: 'Save',
        busy: busy,
        onSave: () async {
          try {
            await submit(() => api.patch('/memberships/${widget.ms['id']}', {'expiryDate': date, 'reason': reason.text}), success: 'Expiry date updated');
            if (mounted) Navigator.pop(context, true);
          } on ApiException catch (_) {}
        },
        children: [
          Text('${widget.ms['plan_name']}: ${fmtDate(widget.ms['start_date'])} – ${fmtDate(widget.ms['expiry_date'])}', style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 16),
          FieldRow([DateField(label: 'New Expiry Date', required: true, value: date, error: errors['expiryDate'], first: parseIso(widget.ms['start_date']), onChanged: (v) => setState(() => date = v))]),
          FieldRow([TextField(controller: reason, maxLines: 2, decoration: deco('Reason', required: true, error: errors['reason'], hint: 'e.g. Compensation for gym closure'))]),
        ],
      );
}
