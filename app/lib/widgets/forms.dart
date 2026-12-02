import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/auth.dart';
import '../core/format.dart';
import 'common.dart';
import 'shell.dart';

/// Opens a form full-screen on phones, as a dialog elsewhere. Returns true when saved.
Future<dynamic> showForm(BuildContext context, Widget form) => isPhone(context)
    ? Navigator.of(context).push<dynamic>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => form))
    : showDialog<dynamic>(context: context, builder: (_) => Dialog(clipBehavior: Clip.antiAlias, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680, maxHeight: 860), child: form)));

/// Common frame for forms: title bar, scrollable body, action footer.
class FormFrame extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final String saveLabel;
  final bool busy;
  final VoidCallback? onSave;
  final Color? saveColor;
  final IconData? saveIcon;
  const FormFrame({super.key, required this.title, required this.children, required this.saveLabel, required this.busy, this.onSave, this.saveColor, this.saveIcon});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(title), automaticallyImplyLeading: false,
          actions: [IconButton(tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
      body: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFF1F5F9)))),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: saveColor != null ? FilledButton.styleFrom(backgroundColor: saveColor) : null,
              onPressed: busy ? null : onSave,
              icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(saveIcon ?? Icons.check),
              label: Text(saveLabel),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Row of fields that stacks on narrow widths.
class FieldRow extends StatelessWidget {
  final List<Widget> children;
  const FieldRow(this.children, {super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        if (box.maxWidth < 480) return Column(children: [for (final ch in children) Padding(padding: const EdgeInsets.only(bottom: 14), child: ch)]);
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: children[i])],
          ]),
        );
      });
}

InputDecoration deco(String label, {String? error, String? hint, bool required = false, Widget? suffix, String? helper}) =>
    InputDecoration(labelText: required ? '$label *' : label, errorText: error, hintText: hint, suffixIcon: suffix, helperText: helper, helperMaxLines: 2, errorMaxLines: 3);

class DateField extends StatelessWidget {
  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final String? error;
  final bool required, enabled;
  final DateTime? first, last;
  final String? helper;
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.error, this.required = false,
      this.enabled = true, this.first, this.last, this.helper});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: !enabled
          ? null
          : () async {
              final init = parseIso(value) ?? DateTime.now();
              final d = await showDatePicker(context: context, initialDate: init, firstDate: first ?? DateTime(1900), lastDate: last ?? DateTime(2100));
              if (d != null) onChanged(isoDate(d));
            },
      child: InputDecorator(
        isEmpty: value == null || value!.isEmpty,
        decoration: deco(label, error: error, required: required, helper: helper, suffix: const Icon(Icons.calendar_today, size: 18))
            .copyWith(enabled: enabled, filled: !enabled, fillColor: const Color(0xFFF1F5F9)),
        child: Text(value == null || value!.isEmpty ? '' : fmtDate(value)),
      ),
    );
  }
}

/// Runs a save, maps server validation details to field errors and shows toasts.
mixin SubmitMixin<T extends StatefulWidget> on State<T> {
  Map<String, String> errors = {};
  bool busy = false;
  Future<dynamic> submit(Future<dynamic> Function() fn, {String? success, Set<String> silentCodes = const {}}) async {
    setState(() { busy = true; errors = {}; });
    try {
      final r = await fn();
      if (success != null && mounted) toast(context, success);
      return r;
    } on ApiException catch (e) {
      if (mounted) setState(() => errors = e.details);
      if (!silentCodes.contains(e.code) && mounted) toast(context, e.message, error: true);
      rethrow;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

// ======================================================================= Member
class MemberForm extends StatefulWidget {
  final Map<String, dynamic>? member;
  const MemberForm({super.key, this.member});
  @override
  State<MemberForm> createState() => _MemberFormState();
}

class _MemberFormState extends State<MemberForm> with SubmitMixin {
  final c = <String, TextEditingController>{};
  String gender = '', status = 'active';
  String? dob, joining = todayIso();
  bool optIn = true;
  String? photoData; // data URL
  bool removePhoto = false;
  static const textFields = ['full_name', 'phone', 'email', 'address', 'emergency_contact_name', 'emergency_contact_phone', 'whatsapp_number', 'notes'];

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    for (final k in textFields) {
      c[k] = TextEditingController(text: m?[k]?.toString() ?? '');
    }
    if (m != null) {
      gender = m['gender'] ?? '';
      dob = m['date_of_birth'];
      joining = m['joining_date'];
      optIn = m['whatsapp_opt_in'] == true;
      status = m['status'] ?? 'active';
    }
  }

  Future<void> pickPhoto(ImageSource src) async {
    final f = await ImagePicker().pickImage(source: src, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (f == null) return;
    final bytes = await f.readAsBytes();
    setState(() { photoData = 'data:image/jpeg;base64,${base64Encode(bytes)}'; removePhoto = false; });
  }

  Future<void> save({bool confirmDuplicate = false}) async {
    final body = {
      for (final k in textFields) k: c[k]!.text,
      'gender': gender, 'date_of_birth': dob, 'joining_date': joining, 'whatsapp_opt_in': optIn, 'status': status,
      'confirmDuplicate': confirmDuplicate,
      if (photoData != null) 'photo': photoData,
      if (removePhoto) 'photo': null,
    };
    try {
      final r = await submit(
          () => widget.member == null ? api.post('/members', body) : api.put('/members/${widget.member!['id']}', body),
          success: widget.member == null ? 'Member added' : 'Member updated', silentCodes: {'POSSIBLE_DUPLICATE'});
      bumpNotifications();
      if (mounted) Navigator.pop(context, r);
    } on ApiException catch (e) {
      if (e.code == 'POSSIBLE_DUPLICATE' && mounted) {
        final ok = await confirmDialog(context, title: 'Possible duplicate', message: e.message, confirm: 'Save anyway');
        if (ok != null) save(confirmDuplicate: true);
      }
    }
  }

  Widget tf(String k, String label, {bool required = false, TextInputType? type, int lines = 1, String? helper}) => TextField(
      controller: c[k], keyboardType: type, maxLines: lines, decoration: deco(label, error: errors[k], required: required, helper: helper));

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    final hasPhoto = !removePhoto && (photoData != null || m?['photo_path'] != null);
    return FormFrame(
      title: m == null ? 'Add New Member' : 'Edit ${m['full_name']}',
      saveLabel: m == null ? 'Add Member' : 'Save Changes',
      busy: busy,
      onSave: save,
      children: [
        Row(children: [
          CircleAvatar(
            radius: 36,
            backgroundColor: const Color(0xFFE0E7FF),
            foregroundImage: photoData != null
                ? MemoryImage(base64Decode(photoData!.split(',').last))
                : (hasPhoto ? NetworkImage(api.photoUrl(m!['id'])) : null) as ImageProvider?,
            child: const Icon(Icons.person, color: brand, size: 32),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(onPressed: () => pickPhoto(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Camera')),
              OutlinedButton.icon(onPressed: () => pickPhoto(ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined), label: const Text('Gallery')),
              if (hasPhoto) TextButton(onPressed: () => setState(() { photoData = null; removePhoto = true; }), child: const Text('Remove', style: TextStyle(color: badRed))),
              if (errors['photo'] != null) Text(errors['photo']!, style: const TextStyle(color: badRed, fontSize: 12)),
            ]),
          ),
        ]),
        const SizedBox(height: 20),
        FieldRow([tf('full_name', 'Full Name', required: true), tf('phone', 'Phone Number', required: true, type: TextInputType.phone)]),
        FieldRow([
          DropdownButtonFormField<String>(
            value: gender.isEmpty ? null : gender,
            decoration: deco('Gender', error: errors['gender']),
            items: const [DropdownMenuItem(value: 'male', child: Text('Male')), DropdownMenuItem(value: 'female', child: Text('Female')), DropdownMenuItem(value: 'other', child: Text('Other'))],
            onChanged: (v) => setState(() => gender = v ?? ''),
          ),
          DateField(label: 'Date of Birth', value: dob, error: errors['date_of_birth'], last: DateTime.now(), onChanged: (v) => setState(() => dob = v)),
        ]),
        FieldRow([tf('email', 'Email', type: TextInputType.emailAddress),
          DateField(label: 'Joining Date', required: true, value: joining, error: errors['joining_date'], onChanged: (v) => setState(() => joining = v))]),
        FieldRow([tf('address', 'Address', lines: 2)]),
        FieldRow([tf('emergency_contact_name', 'Emergency Contact Name'), tf('emergency_contact_phone', 'Emergency Contact Number', type: TextInputType.phone)]),
        FieldRow([tf('whatsapp_number', 'WhatsApp Number', type: TextInputType.phone, helper: 'Leave blank to use the phone number')]),
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
          child: CheckboxListTile(
            value: optIn,
            onChanged: (v) => setState(() => optIn = v ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Member agrees to receive membership reminders on WhatsApp'),
          ),
        ),
        if (m != null)
          FieldRow([
            DropdownButtonFormField<String>(
              value: status,
              decoration: deco('Member Status', error: errors['status']),
              items: const [DropdownMenuItem(value: 'active', child: Text('Active')), DropdownMenuItem(value: 'inactive', child: Text('Inactive')), DropdownMenuItem(value: 'suspended', child: Text('Suspended'))],
              onChanged: (v) => setState(() => status = v ?? 'active'),
            ),
          ]),
        FieldRow([tf('notes', 'Notes', lines: 2)]),
      ],
    );
  }
}

// ======================================================================= Member picker
class MemberPicker extends StatelessWidget {
  final Map<String, dynamic>? value;
  final ValueChanged<Map<String, dynamic>?> onChanged;
  final String? error;
  final bool locked;
  const MemberPicker({super.key, required this.value, required this.onChanged, this.error, this.locked = false});
  @override
  Widget build(BuildContext context) {
    if (value != null) {
      return InputDecorator(
        decoration: deco('Member', required: true, error: error),
        child: Row(children: [
          Expanded(child: Text('${value!['full_name']} · ${value!['member_code']}', style: const TextStyle(fontWeight: FontWeight.w600))),
          if (!locked) TextButton(onPressed: () => onChanged(null), child: const Text('Change')),
        ]),
      );
    }
    return Autocomplete<Map<String, dynamic>>(
      displayStringForOption: (m) => m['full_name'],
      optionsBuilder: (t) async {
        if (t.text.trim().length < 2) return const [];
        final r = await api.get('/search', {'q': t.text.trim()});
        return (r['members'] as List).cast<Map<String, dynamic>>();
      },
      onSelected: onChanged,
      fieldViewBuilder: (c, ctrl, focus, _) => TextField(controller: ctrl, focusNode: focus,
          decoration: deco('Member', required: true, error: error, hint: 'Search by name, phone or ID', suffix: const Icon(Icons.search))),
      optionsViewBuilder: (c, onSel, opts) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280, maxWidth: 560),
            child: ListView(shrinkWrap: true, children: [
              for (final m in opts)
                ListTile(title: Text(m['full_name']), subtitle: Text('${m['member_code']} · ${m['phone']}${m['status'] != 'active' ? ' · ${m['status']}' : ''}'), onTap: () => onSel(m)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ======================================================================= Payment sub-form
class PaymentFields extends StatelessWidget {
  final Map<String, dynamic> p;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final Map<String, String> errors;
  final num finalAmount;
  final String prefix;
  final bool allowRefund;
  const PaymentFields({super.key, required this.p, required this.onChanged, required this.errors, required this.finalAmount, this.prefix = '', this.allowRefund = false});
  @override
  Widget build(BuildContext context) {
    String? e(String k) => errors['$prefix$k'];
    void set(String k, dynamic v) => onChanged({...p, k: v});
    final needsMethod = ['paid', 'partial', 'refunded'].contains(p['status']);
    final needsRef = needsMethod && ['upi', 'card', 'bank_transfer'].contains(p['method']);
    return Column(children: [
      FieldRow([
        DropdownButtonFormField<String>(
          value: p['status'],
          decoration: deco('Payment Status', required: true, error: e('status')),
          items: [for (final s in ['paid', 'partial', 'pending', 'failed', if (allowRefund) 'refunded']) DropdownMenuItem(value: s, child: Text(cap(s)))],
          onChanged: (v) => set('status', v),
        ),
        if (p['status'] == 'partial')
          TextFormField(
            initialValue: p['amountPaid']?.toString() ?? '',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: deco('Amount Received (₹)', required: true, error: e('amountPaid'),
                helper: 'Balance due: ${inr((finalAmount - (num.tryParse('${p['amountPaid']}') ?? 0)).clamp(0, double.infinity))}'),
            onChanged: (v) => set('amountPaid', v),
          ),
      ]),
      FieldRow([
        DropdownButtonFormField<String>(
          value: (p['method'] ?? '').isEmpty ? null : p['method'],
          decoration: deco('Payment Method', required: needsMethod, error: e('method')),
          items: [for (final m in methodLabel.entries) DropdownMenuItem(value: m.key, child: Text(m.value))],
          onChanged: (v) => set('method', v),
        ),
        DateField(label: 'Payment Date', required: true, value: p['date'], error: e('date'), last: DateTime.now(), onChanged: (v) => set('date', v)),
      ]),
      FieldRow([
        TextFormField(
          initialValue: p['transactionRef'] ?? '',
          decoration: deco('Transaction / Receipt No.', required: needsRef, error: e('transactionRef'), hint: p['method'] == 'cash' ? 'Optional receipt number' : 'UPI ref / txn ID'),
          onChanged: (v) => set('transactionRef', v),
        ),
      ]),
      FieldRow([TextFormField(initialValue: p['notes'] ?? '', decoration: deco('Payment Notes', error: e('notes')), onChanged: (v) => set('notes', v))]),
    ]);
  }
}

Map<String, dynamic> emptyPayment() => {'status': 'paid', 'method': 'upi', 'date': todayIso(), 'amountPaid': '', 'transactionRef': '', 'notes': ''};

// ======================================================================= Assign / renew
class AssignPlanForm extends StatefulWidget {
  final Map<String, dynamic>? member;
  final bool renew;
  const AssignPlanForm({super.key, this.member, this.renew = false});
  @override
  State<AssignPlanForm> createState() => _AssignPlanFormState();
}

class _AssignPlanFormState extends State<AssignPlanForm> with SubmitMixin {
  Map<String, dynamic>? member;
  List plans = [];
  int? planId;
  String? start = todayIso(), expiry, calcExpiry;
  bool manualExpiry = false;
  final discount = TextEditingController(text: '0'), notes = TextEditingController();
  Map<String, dynamic> pay = emptyPayment();

  Map? get plan => plans.cast<Map?>().firstWhere((p) => p!['id'] == planId, orElse: () => null);
  num get finalAmount => ((plan?['price'] ?? 0) as num) - (num.tryParse(discount.text) ?? 0);

  @override
  void initState() {
    super.initState();
    member = widget.member;
    api.get('/plans', {'status': 'active'}).then((r) => setState(() => plans = r));
  }

  Future<void> onPlan(int? id) async {
    setState(() => planId = id);
    if (id == null || member == null) return;
    final r = await api.get('/memberships/calculate', {'planId': id, 'memberId': member!['id']});
    setState(() { start = r['startDate']; calcExpiry = r['expiryDate']; expiry = r['expiryDate']; manualExpiry = false; });
  }

  Future<void> onStart(String v) async {
    setState(() => start = v);
    if (planId == null) return;
    final r = await api.get('/memberships/calculate', {'planId': planId, 'startDate': v});
    setState(() { calcExpiry = r['expiryDate']; if (!manualExpiry) expiry = r['expiryDate']; });
  }

  Future<void> save({bool allowOverlap = false}) async {
    try {
      await submit(() => api.post('/memberships', {
            'memberId': member?['id'], 'planId': planId, 'startDate': start, if (manualExpiry) 'expiryDate': expiry,
            'discount': num.tryParse(discount.text) ?? discount.text, 'notes': notes.text, 'allowOverlap': allowOverlap, 'payment': pay,
          }), success: widget.renew ? 'Membership renewed' : 'Plan assigned', silentCodes: {'OVERLAP'});
      bumpNotifications();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (e.code == 'OVERLAP' && mounted) {
        final ok = await confirmDialog(context, title: 'Overlapping membership', message: e.message, confirm: 'Save anyway');
        if (ok != null) save(allowOverlap: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return FormFrame(
      title: widget.renew ? 'Renew Membership' : 'Assign Plan to Member',
      saveLabel: widget.renew ? 'Save Renewal' : 'Assign Plan',
      busy: busy,
      onSave: save,
      children: [
        FieldRow([MemberPicker(value: member, locked: widget.member != null, error: errors['memberId'], onChanged: (m) => setState(() => member = m))]),
        FieldRow([
          DropdownButtonFormField<int>(
            value: planId,
            isExpanded: true,
            decoration: deco('Select Plan', required: true, error: errors['planId']),
            items: [for (final p in plans) DropdownMenuItem(value: p['id'] as int, child: Text('${p['name']} — ${durationText(p['duration_value'], p['duration_unit'])} — ${inr(p['price'])}', overflow: TextOverflow.ellipsis))],
            onChanged: member == null ? null : onPlan,
            hint: Text(member == null ? 'Select a member first' : 'Choose a plan'),
          ),
        ]),
        FieldRow([
          DateField(label: 'Plan Start Date', required: true, value: start, error: errors['startDate'], onChanged: onStart),
          DateField(
            label: 'Plan Expiry Date', value: expiry, enabled: manualExpiry, error: errors['expiryDate'],
            first: parseIso(start), onChanged: (v) => setState(() => expiry = v),
            helper: p == null ? null : manualExpiry ? 'Calculated: ${fmtDate(calcExpiry)}' : 'Auto-calculated from plan duration',
          ),
        ]),
        if (p != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() { manualExpiry = !manualExpiry; if (!manualExpiry) expiry = calcExpiry; }),
              icon: Icon(manualExpiry ? Icons.restart_alt : Icons.edit_calendar, size: 18),
              label: Text(manualExpiry ? 'Use calculated expiry' : 'Adjust expiry manually'),
            ),
          ),
        if (p != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFEEF2FF), borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
              _kv('Duration', durationText(p['duration_value'], p['duration_unit'])),
              _kv('Plan Price', inr(p['price'])),
              _kv('Final Amount', inr(finalAmount), strong: true),
            ]),
          ),
        FieldRow([
          TextField(controller: discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}),
              decoration: deco('Discount (₹)', error: errors['discount'])),
          TextField(controller: notes, decoration: deco('Membership Notes')),
        ]),
        const Padding(padding: EdgeInsets.only(bottom: 10), child: Text('Payment Details', style: TextStyle(fontWeight: FontWeight.w600))),
        PaymentFields(p: pay, onChanged: (v) => setState(() => pay = v), errors: errors, finalAmount: finalAmount, prefix: 'payment.'),
      ],
    );
  }
}

Widget _kv(String k, String v, {bool strong = false}) => Column(children: [
      Text(k, style: const TextStyle(fontSize: 12, color: brand)),
      Text(v, style: TextStyle(fontWeight: FontWeight.bold, color: strong ? brand : null)),
    ]);

// ======================================================================= Payments
class PaymentForm extends StatefulWidget {
  final Map<String, dynamic>? member;
  final Map<String, dynamic>? membership; // {id, due}
  const PaymentForm({super.key, this.member, this.membership});
  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> with SubmitMixin {
  Map<String, dynamic>? member;
  List outstanding = [];
  int? membershipId;
  final amount = TextEditingController(), discount = TextEditingController(text: '0'), planName = TextEditingController();
  Map<String, dynamic> pay = emptyPayment();
  num get finalAmount => (num.tryParse(amount.text) ?? 0) - (num.tryParse(discount.text) ?? 0);

  @override
  void initState() {
    super.initState();
    member = widget.member;
    membershipId = widget.membership?['id'];
    if (widget.membership?['due'] != null) amount.text = '${widget.membership!['due']}';
    _loadOutstanding();
  }

  Future<void> _loadOutstanding() async {
    if (member == null) return setState(() => outstanding = []);
    final d = await api.get('/members/${member!['id']}');
    setState(() => outstanding = (d['memberships'] as List).where((m) => (m['due'] as num) > 0).toList());
  }

  Future<void> save() async {
    try {
      await submit(() => api.post('/payments', {
            'memberId': member?['id'], 'membershipId': membershipId, 'amount': amount.text, 'discount': discount.text, 'planName': planName.text, ...pay,
          }), success: 'Payment recorded');
      bumpNotifications();
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ms = outstanding.cast<Map?>().firstWhere((m) => m!['id'] == membershipId, orElse: () => null);
    return FormFrame(title: 'Add Payment', saveLabel: 'Save Payment', busy: busy, onSave: save, children: [
      FieldRow([MemberPicker(value: member, locked: widget.member != null, error: errors['memberId'], onChanged: (m) { setState(() => member = m); _loadOutstanding(); })]),
      FieldRow([
        DropdownButtonFormField<int?>(
          value: outstanding.any((m) => m['id'] == membershipId) ? membershipId : null,
          isExpanded: true,
          decoration: deco('Payment For', error: errors['membershipId']),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('Other charge (not linked to a membership)')),
            for (final m in outstanding)
              DropdownMenuItem<int?>(value: m['id'], child: Text('${m['plan_name']} (${fmtDate(m['start_date'])} – ${fmtDate(m['expiry_date'])}) · Due ${inr(m['due'])}', overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setState(() {
            membershipId = v;
            final m = outstanding.cast<Map?>().firstWhere((x) => x!['id'] == v, orElse: () => null);
            amount.text = m == null ? '' : '${m['due']}';
          }),
        ),
      ]),
      if (membershipId == null) FieldRow([TextField(controller: planName, decoration: deco('Description / Plan', hint: 'e.g. Personal Training add-on'))]),
      FieldRow([
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}),
            decoration: deco('Amount (₹)', required: true, error: errors['amount'], helper: ms != null ? 'Outstanding: ${inr(ms['due'])}' : null)),
        TextField(controller: discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}),
            decoration: deco('Discount (₹)', error: errors['discount'])),
        InputDecorator(decoration: deco('Final Amount'), child: Text(inr(finalAmount), style: const TextStyle(fontWeight: FontWeight.bold, color: brand))),
      ]),
      PaymentFields(p: pay, onChanged: (v) => setState(() => pay = v), errors: errors, finalAmount: finalAmount),
    ]);
  }
}

class EditPaymentForm extends StatefulWidget {
  final Map<String, dynamic> payment;
  const EditPaymentForm({super.key, required this.payment});
  @override
  State<EditPaymentForm> createState() => _EditPaymentFormState();
}

class _EditPaymentFormState extends State<EditPaymentForm> with SubmitMixin {
  late Map<String, dynamic> pay;
  @override
  void initState() {
    super.initState();
    final p = widget.payment;
    pay = {'status': p['status'], 'method': p['payment_method'] ?? '', 'date': p['payment_date'], 'amountPaid': p['amount_paid'] ?? '', 'transactionRef': p['transaction_ref'] ?? '', 'notes': p['notes'] ?? ''};
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.payment;
    final isAdmin = context.read<AuthState>().isAdmin;
    return FormFrame(
      title: 'Update Payment ${p['payment_code']}',
      saveLabel: 'Save',
      busy: busy,
      onSave: () async {
        try {
          await submit(() => api.put('/payments/${p['id']}', pay), success: 'Payment updated');
          bumpNotifications();
          if (mounted) Navigator.pop(context, true);
        } on ApiException catch (_) {}
      },
      children: [
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
          child: Text('${p['full_name'] ?? ''} · ${p['plan_name'] ?? 'Other'} · Final amount ${inr(p['final_amount'])}'),
        ),
        PaymentFields(p: pay, onChanged: (v) => setState(() => pay = v), errors: errors, finalAmount: p['final_amount'], allowRefund: isAdmin),
      ],
    );
  }
}

// ======================================================================= Plans
class PlanForm extends StatefulWidget {
  final Map<String, dynamic>? plan;
  const PlanForm({super.key, this.plan});
  @override
  State<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<PlanForm> with SubmitMixin {
  late final name = TextEditingController(text: widget.plan?['name'] ?? '');
  late final dur = TextEditingController(text: '${widget.plan?['duration_value'] ?? 1}');
  late final price = TextEditingController(text: widget.plan?['price']?.toString() ?? '');
  late final desc = TextEditingController(text: widget.plan?['description'] ?? '');
  late String unit = widget.plan?['duration_unit'] ?? 'months', status = widget.plan?['status'] ?? 'active';

  @override
  Widget build(BuildContext context) {
    final p = widget.plan;
    return FormFrame(
      title: p == null ? 'Create Plan' : 'Edit Plan',
      saveLabel: p == null ? 'Create Plan' : 'Save',
      busy: busy,
      onSave: () async {
        final body = {'name': name.text, 'duration_value': dur.text, 'duration_unit': unit, 'price': price.text, 'description': desc.text, 'status': status};
        try {
          await submit(() => p == null ? api.post('/plans', body) : api.put('/plans/${p['id']}', body), success: p == null ? 'Plan created' : 'Plan updated');
          if (mounted) Navigator.pop(context, true);
        } on ApiException catch (_) {}
      },
      children: [
        FieldRow([TextField(controller: name, decoration: deco('Plan Name', required: true, error: errors['name'], hint: 'e.g. 3 Months'))]),
        FieldRow([
          TextField(controller: dur, keyboardType: TextInputType.number, decoration: deco('Duration', required: true, error: errors['duration_value'])),
          DropdownButtonFormField<String>(value: unit, decoration: deco('Unit', required: true),
              items: const [DropdownMenuItem(value: 'months', child: Text('Months')), DropdownMenuItem(value: 'days', child: Text('Days'))], onChanged: (v) => setState(() => unit = v!)),
        ]),
        FieldRow([
          TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: deco('Price (₹)', required: true, error: errors['price'])),
          DropdownButtonFormField<String>(value: status, decoration: deco('Status'),
              items: const [DropdownMenuItem(value: 'active', child: Text('Active')), DropdownMenuItem(value: 'inactive', child: Text('Inactive'))], onChanged: (v) => setState(() => status = v!)),
        ]),
        FieldRow([TextField(controller: desc, maxLines: 3, decoration: deco('Description'))]),
        if (p != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(10)),
            child: const Text('Changing the price affects new memberships only. Existing memberships and payments keep the price recorded at the time.',
                style: TextStyle(color: Color(0xFF92400E), fontSize: 13)),
          ),
      ],
    );
  }
}

// ======================================================================= WhatsApp send with preview
class WhatsAppSendForm extends StatefulWidget {
  final int memberId;
  const WhatsAppSendForm({super.key, required this.memberId});
  @override
  State<WhatsAppSendForm> createState() => _WhatsAppSendFormState();
}

class _WhatsAppSendFormState extends State<WhatsAppSendForm> {
  Map<String, dynamic>? p;
  String? type;
  final body = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await api.get('/whatsapp/preview/${widget.memberId}', {'type': type});
      setState(() { p = Map<String, dynamic>.from(r); type = r['type']; body.text = r['body']; });
    } catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    }
  }

  Future<void> send({bool force = false}) async {
    if (!force && p!['alreadySent'] != null) {
      final a = p!['alreadySent'];
      final ok = await confirmDialog(context, title: 'Already sent',
          message: 'This ${waTypeLabel[p!['type']]} was already sent on ${fmtDate(a['sentAt'])} (${a['status']}). Send it again?', confirm: 'Send again');
      if (ok == null) return;
      force = true;
    }
    setState(() => busy = true);
    try {
      final r = await api.post('/whatsapp/send', {'memberId': widget.memberId, 'type': p!['type'], 'body': body.text, 'force': force});
      if (!mounted) return;
      r['status'] == 'failed' ? toast(context, 'Message failed: ${r['error']}', error: true) : toast(context, 'WhatsApp message sent to ${p!['memberName']}');
      bumpNotifications();
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = p;
    return FormFrame(
      title: 'Send WhatsApp Message',
      saveLabel: 'Confirm & Send',
      saveIcon: Icons.send,
      saveColor: const Color(0xFF059669),
      busy: busy || d == null,
      onSave: d == null || d['eligible'] != true ? null : () => send(),
      children: d == null
          ? [const Center(child: CircularProgressIndicator())]
          : [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
                child: Wrap(spacing: 24, runSpacing: 10, children: [
                  KV('Member', Text(d['memberName'], style: const TextStyle(fontWeight: FontWeight.w600))),
                  KV('WhatsApp', Text(d['to'] != null ? '+${d['to']}' : 'Not valid', style: TextStyle(color: d['to'] == null ? badRed : null))),
                  KV('Plan', Text(d['planName'] ?? '—')),
                  KV('Expiry', Text('${fmtDate(d['expiryDate'])}${d['daysRemaining'] != null ? ' (${d['daysRemaining']}d)' : ''}')),
                ]),
              ),
              const SizedBox(height: 12),
              if (d['eligible'] != true) _banner(Icons.warning_amber_rounded, 'Cannot send: ${d['ineligibleReason']}', const Color(0xFFFEF2F2), badRed),
              if (d['alreadySent'] != null)
                _banner(Icons.info_outline, 'Already sent on ${fmtDate(d['alreadySent']['sentAt'])} — status: ${d['alreadySent']['status']}', const Color(0xFFFFFBEB), const Color(0xFF92400E)),
              FieldRow([
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: deco('Message Type'),
                  items: [for (final t in ['general', 'before_7', 'before_3', 'before_1', 'expiry_day', 'after_expiry']) DropdownMenuItem(value: t, child: Text(waTypeLabel[t]!))],
                  onChanged: (v) { type = v; _load(); },
                ),
              ]),
              FieldRow([TextField(controller: body, maxLines: 7, onChanged: (_) => setState(() {}),
                  decoration: deco('Message Preview', helper: '${body.text.length} characters · you can edit before sending'))]),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: const Color(0xFFE5DDD5), borderRadius: BorderRadius.circular(12)),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 440),
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(color: Color(0xFFDCF8C6), borderRadius: BorderRadius.only(topLeft: Radius.circular(10), bottomLeft: Radius.circular(10), bottomRight: Radius.circular(10))),
                    child: Text(body.text),
                  ),
                ),
              ),
            ],
    );
  }
}

Widget _banner(IconData i, String t, Color bg, Color fg) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [Icon(i, color: fg, size: 18), const SizedBox(width: 8), Expanded(child: Text(t, style: TextStyle(color: fg)))]),
    );

