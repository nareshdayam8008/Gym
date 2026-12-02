import 'package:flutter/material.dart';

import '../core/api.dart';

const brand = Color(0xFF4F46E5);
const chartBlue = Color(0xFF257DE0); // validated categorical slot 1
const okGreen = Color(0xFF16A34A);
const warnAmber = Color(0xFFF59E0B);
const badRed = Color(0xFFDC2626);

bool isWide(BuildContext c) => MediaQuery.sizeOf(c).width >= 900;
bool isPhone(BuildContext c) => MediaQuery.sizeOf(c).width < 600;

// ------------------------------------------------------------------ Status badges
class _B {
  final Color fg, bg;
  final String label;
  final IconData icon;
  const _B(this.fg, this.bg, this.label, this.icon);
}

const _badges = {
  'active': _B(Color(0xFF047857), Color(0xFFECFDF5), 'Active', Icons.check_circle_outline),
  'expiring': _B(Color(0xFF92400E), Color(0xFFFFFBEB), 'Expiring Soon', Icons.warning_amber_rounded),
  'expired': _B(Color(0xFFB91C1C), Color(0xFFFEF2F2), 'Expired', Icons.cancel_outlined),
  'upcoming': _B(Color(0xFF0369A1), Color(0xFFF0F9FF), 'Upcoming', Icons.schedule),
  'cancelled': _B(Color(0xFF64748B), Color(0xFFF1F5F9), 'Cancelled', Icons.block),
  'inactive': _B(Color(0xFF475569), Color(0xFFF1F5F9), 'Inactive', Icons.remove_circle_outline),
  'suspended': _B(Color(0xFF7E22CE), Color(0xFFFAF5FF), 'Suspended', Icons.block),
  'no_plan': _B(Color(0xFF475569), Color(0xFFF1F5F9), 'No Plan', Icons.remove_circle_outline),
  'paid': _B(Color(0xFF047857), Color(0xFFECFDF5), 'Paid', Icons.check_circle_outline),
  'partial': _B(Color(0xFFC2410C), Color(0xFFFFF7ED), 'Partial', Icons.schedule),
  'pending': _B(Color(0xFFC2410C), Color(0xFFFFF7ED), 'Pending', Icons.schedule),
  'failed': _B(Color(0xFFB91C1C), Color(0xFFFEF2F2), 'Failed', Icons.cancel_outlined),
  'refunded': _B(Color(0xFF475569), Color(0xFFF1F5F9), 'Refunded', Icons.remove_circle_outline),
  'sent': _B(Color(0xFF0369A1), Color(0xFFF0F9FF), 'Sent', Icons.check),
  'delivered': _B(Color(0xFF047857), Color(0xFFECFDF5), 'Delivered', Icons.done_all),
  'read': _B(Color(0xFF4338CA), Color(0xFFEEF2FF), 'Read', Icons.done_all),
};

/// Colour + icon + label, so status is never conveyed by colour alone.
class StatusBadge extends StatelessWidget {
  final String status;
  final String? label;
  const StatusBadge(this.status, {super.key, this.label});
  @override
  Widget build(BuildContext context) {
    final b = _badges[status] ?? _B(const Color(0xFF475569), const Color(0xFFF1F5F9), status, Icons.circle_outlined);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: b.bg, borderRadius: BorderRadius.circular(20), border: Border.all(color: b.fg.withValues(alpha: .25))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(b.icon, size: 13, color: b.fg),
        const SizedBox(width: 4),
        Text(label ?? b.label, style: TextStyle(color: b.fg, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Layout pieces
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const PageHeader(this.title, {super.key, this.subtitle, this.actions = const []});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.end, spacing: 12, runSpacing: 12, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(title, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
          if (subtitle != null) Text(subtitle!, style: const TextStyle(color: Colors.black54)),
        ]),
        if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
      ]),
    );
  }
}

class SectionCard extends StatelessWidget {
  final String? title;
  final List<Widget> actions;
  final Widget child;
  final EdgeInsets padding;
  const SectionCard({super.key, this.title, this.actions = const [], required this.child, this.padding = const EdgeInsets.all(16)});
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (title != null || actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
              Text(title ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ]),
          ),
        if (title != null || actions.isNotEmpty) const Divider(height: 1),
        Padding(padding: padding, child: child),
      ]),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? sub;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.label, required this.value, required this.icon, required this.color, this.sub, this.onTap});
  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label.toUpperCase(), style: const TextStyle(fontSize: 11, letterSpacing: .5, color: Colors.black54, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                    child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold))),
                if (sub != null) Text(sub!, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ),
            if (!isPhone(context))
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: color.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: color, size: 22),
              ),
          ]),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final String title;
  final Widget? action;
  const EmptyState(this.title, {super.key, this.action});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(children: [
          const Icon(Icons.inbox_outlined, size: 36, color: Colors.black26),
          const SizedBox(height: 8),
          Text(title, style: const TextStyle(color: Colors.black54, fontWeight: FontWeight.w500), textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ]),
      );
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorView(this.message, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: badRed, size: 36),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Try again')),
          ]),
        ),
      );
}

/// Loads data from the API and rebuilds; exposes reload() via a key.
class Loader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback reload) builder;
  final Object? deps;
  const Loader({super.key, required this.load, required this.builder, this.deps});
  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? data;
  String? error;
  bool loading = true;
  int _seq = 0;
  @override
  void initState() {
    super.initState();
    reload();
  }

  @override
  void didUpdateWidget(covariant Loader<T> old) {
    super.didUpdateWidget(old);
    if (old.deps != widget.deps) reload();
  }

  Future<void> reload() async {
    final n = ++_seq;
    setState(() => loading = true);
    try {
      final d = await widget.load();
      if (mounted && n == _seq) setState(() { data = d; error = null; loading = false; });
    } catch (e) {
      if (mounted && n == _seq) setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error != null && data == null) return ErrorView(error!, onRetry: reload);
    if (data == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    return Stack(children: [
      widget.builder(context, data as T, reload),
      if (loading) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator(minHeight: 2)),
    ]);
  }
}

class Pager extends StatelessWidget {
  final int page, pageSize, total;
  final ValueChanged<int> onPage;
  const Pager({super.key, required this.page, required this.pageSize, required this.total, required this.onPage});
  @override
  Widget build(BuildContext context) {
    if (total == 0) return const SizedBox.shrink();
    final pages = (total / pageSize).ceil().clamp(1, 1 << 30);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(children: [
        Text('${(page - 1) * pageSize + 1}–${(page * pageSize).clamp(0, total)} of $total', style: const TextStyle(color: Colors.black54)),
        const Spacer(),
        IconButton(tooltip: 'Previous page', onPressed: page > 1 ? () => onPage(page - 1) : null, icon: const Icon(Icons.chevron_left)),
        Text('$page / $pages'),
        IconButton(tooltip: 'Next page', onPressed: page < pages ? () => onPage(page + 1) : null, icon: const Icon(Icons.chevron_right)),
      ]),
    );
  }
}

class MemberAvatar extends StatelessWidget {
  final int id;
  final String name;
  final String? photo;
  final double radius;
  const MemberAvatar({super.key, required this.id, required this.name, this.photo, this.radius = 20});
  @override
  Widget build(BuildContext context) {
    final initials = name.trim().split(RegExp(r'\s+')).take(2).map((p) => p.isEmpty ? '' : p[0]).join().toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFE0E7FF),
      foregroundImage: photo != null ? NetworkImage(api.photoUrl(id)) : null,
      child: Text(initials, style: TextStyle(color: brand, fontWeight: FontWeight.bold, fontSize: radius * .7)),
    );
  }
}

// ------------------------------------------------------------------ Feedback
void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        Icon(error ? Icons.error_outline : Icons.check_circle_outline, color: Colors.white),
        const SizedBox(width: 10),
        Expanded(child: Text(msg)),
      ]),
      backgroundColor: error ? const Color(0xFFB91C1C) : const Color(0xFF0F172A),
      behavior: SnackBarBehavior.floating,
      width: isPhone(context) ? null : 420,
      duration: Duration(seconds: error ? 5 : 3),
    ));
}

/// Confirmation for destructive actions. Returns null if cancelled, else the
/// (possibly empty) reason text.
Future<String?> confirmDialog(BuildContext context,
    {required String title, required String message, String confirm = 'Confirm', bool danger = false, bool requireReason = false}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        icon: danger ? const Icon(Icons.warning_amber_rounded, color: badRed) : null,
        title: Text(title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(message),
            if (requireReason) ...[
              const SizedBox(height: 12),
              TextField(controller: ctrl, autofocus: true, maxLines: 2, onChanged: (_) => setS(() {}),
                  decoration: const InputDecoration(labelText: 'Reason *')),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: badRed) : null,
            onPressed: requireReason && ctrl.text.trim().isEmpty ? null : () => Navigator.pop(c, ctrl.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ Responsive table
class Col {
  final String label;
  final Widget Function(dynamic) cell;
  final bool numeric;
  const Col(this.label, this.cell, {this.numeric = false});
}

/// DataTable on wide screens; tappable cards on phones.
class ResponsiveTable extends StatelessWidget {
  final List rows;
  final List<Col> columns;
  final Widget Function(dynamic) mobileCard;
  final void Function(dynamic)? onTap;
  final String empty;
  const ResponsiveTable({super.key, required this.rows, required this.columns, required this.mobileCard, this.onTap, this.empty = 'Nothing here yet'});
  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyState(empty);
    if (MediaQuery.sizeOf(context).width < 760) {
      return Column(children: [
        for (final r in rows) ...[
          InkWell(onTap: onTap == null ? null : () => onTap!(r), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: mobileCard(r))),
          const Divider(height: 1),
        ],
      ]);
    }
    return LayoutBuilder(
      builder: (c, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: DataTable(
            showCheckboxColumn: false,
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
            headingTextStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.black54),
            dataRowMaxHeight: 64,
            columns: [for (final col in columns) DataColumn(label: Text(col.label.toUpperCase()), numeric: col.numeric)],
            rows: [
              for (final r in rows)
                DataRow(onSelectChanged: onTap == null ? null : (_) => onTap!(r), cells: [for (final col in columns) DataCell(col.cell(r))]),
            ],
          ),
        ),
      ),
    );
  }
}

class KV extends StatelessWidget {
  final String k;
  final Widget v;
  const KV(this.k, this.v, {super.key});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(k.toUpperCase(), style: const TextStyle(fontSize: 11, color: Colors.black45, fontWeight: FontWeight.w600, letterSpacing: .4)),
        const SizedBox(height: 2),
        DefaultTextStyle.merge(style: const TextStyle(fontSize: 14), child: v),
      ]);
}

/// Simple wrapping grid of equal-width children.
class Grid extends StatelessWidget {
  final int columns;
  final List<Widget> children;
  final double gap;
  const Grid({super.key, required this.columns, required this.children, this.gap = 12});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        final w = (box.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
      });
}
