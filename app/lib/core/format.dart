import 'package:intl/intl.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// '2026-12-07' -> '07-Dec-2026'
String fmtDate(dynamic s) {
  if (s == null || s.toString().length < 10) return '—';
  final p = s.toString().substring(0, 10).split('-');
  return '${p[2]}-${_months[int.parse(p[1]) - 1]}-${p[0]}';
}

String fmtDateTime(dynamic s) {
  if (s == null) return '—';
  final d = DateTime.tryParse(s.toString().endsWith('Z') || s.toString().contains('+') ? s.toString() : '${s}Z');
  if (d == null) return '—';
  final l = d.toLocal();
  return '${fmtDate(l.toIso8601String())} ${DateFormat('hh:mm a').format(l)}';
}

String monthLabel(String ym) => '${_months[int.parse(ym.substring(5, 7)) - 1]} ${ym.substring(2, 4)}';

final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _inr2 = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
String inr(dynamic n) {
  final v = (n is num) ? n : num.tryParse('$n') ?? 0;
  return v == v.roundToDouble() ? _inr.format(v) : _inr2.format(v);
}

String isoDate(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
String todayIso() => isoDate(DateTime.now());
DateTime? parseIso(String? s) => s == null || s.isEmpty ? null : DateTime.tryParse(s);

const methodLabel = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card', 'bank_transfer': 'Bank Transfer', 'other': 'Other'};
const payStatuses = ['paid', 'partial', 'pending', 'failed', 'refunded'];
const waTypeLabel = {
  'general': 'Renewal Reminder',
  'before_7': '7-Day Renewal Reminder',
  'before_3': '3-Day Renewal Reminder',
  'before_1': '1-Day Renewal Reminder',
  'expiry_day': 'Expiry Day Reminder',
  'after_expiry': 'After Expiry Reminder',
  'test': 'Test Message',
};
const roleLabel = {'super_admin': 'Super Admin', 'admin': 'Admin', 'staff': 'Staff'};

String daysText(dynamic d) {
  if (d == null) return '—';
  final n = d as int;
  if (n > 0) return '$n day${n == 1 ? '' : 's'} left';
  if (n == 0) return 'Expires today';
  return 'Expired ${-n} day${n == -1 ? '' : 's'} ago';
}

String durationText(int v, String u) {
  if (u == 'months') return v % 12 == 0 ? '${v ~/ 12} Year${v > 12 ? 's' : ''}' : '$v Month${v > 1 ? 's' : ''}';
  return '$v Day${v > 1 ? 's' : ''}';
}

String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
