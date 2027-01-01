import 'package:material_ui/material_ui.dart';

import '../../models/app_user.dart';
import '../../models/expense.dart';
import '../../widgets/simple_markdown_view.dart';

Future<bool> confirmSharingTerms(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Sharing on Monetra'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Share only records you have permission to share. Harassment, impersonation, spam and abusive or illegal content are prohibited. You can report a bill or block a person in Account & Settings.',
            ),
            TextButton(
              onPressed: () => Navigator.push(
                ctx,
                MaterialPageRoute(
                  builder: (_) => const SimpleMarkdownAssetScreen(
                    title: 'Terms and Conditions',
                    assetPath: 'docs/TERMS_AND_CONDITIONS.md',
                  ),
                ),
              ),
              child: const Text('Read the terms'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Agree to terms'),
          ),
        ],
      ),
    ) ??
    false;

class SharingControls extends StatefulWidget {
  const SharingControls({
    super.key,
    required this.uid,
    required this.people,
    required this.bills,
    required this.blocked,
    required this.save,
    required this.report,
  });
  final String uid;
  final List<AppUser> people;
  final List<Expense> bills;
  final Set<String> blocked;
  final Future<void> Function(Set<String>) save;
  final Future<void> Function(String, String, String) report;

  @override
  State<SharingControls> createState() => _SharingControlsState();
}

class _SharingControlsState extends State<SharingControls> {
  late Set<String> blocked = {...widget.blocked};
  bool busy = false;

  Future<void> _act(String kind, String id, String action) async {
    if (busy) return;
    final isBlock = action == 'block';
    final undo = blocked.contains(id);
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(
          isBlock
              ? (undo ? 'Unblock this person?' : 'Block on this device?')
              : 'Report this ${kind == 'bill' ? 'bill' : 'person'}?',
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              isBlock
                  ? 'Blocking hides this person and bills involving them on this device, including totals. Other participants keep their records. Unblocking restores them.'
                  : 'Monetra will receive your account ID, the selected record ID and your reason for review.',
            ),
          ),
          for (final choice
              in isBlock
                  ? [undo ? 'Unblock' : 'Block']
                  : [
                      'Harassment',
                      'Spam or impersonation',
                      'Inappropriate content',
                      'Other',
                    ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, choice),
              child: Text(choice),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    setState(() => busy = true);
    try {
      if (isBlock) {
        final next = {...blocked};
        if (undo) {
          next.remove(id);
        } else {
          next.add(id);
        }
        await widget.save(next);
        blocked = next;
      } else {
        await widget.report(kind, id, reason);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isBlock
                  ? 'Sharing preferences saved.'
                  : 'Report sent for review.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not complete this action. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = {for (final p in widget.people) p.uid: p.displayName};
    final peers = {
      ...names.keys,
      ...blocked,
      for (final bill in widget.bills) ...bill.participantIds,
    }..remove(widget.uid);
    final bills = widget.bills.where(
      (e) => e.isSplit && !e.participantIds.any(blocked.contains),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Sharing controls')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (peers.isEmpty)
              const Text('Split partners and shared bills will appear here.'),
            for (final id in peers)
              ListTile(
                title: Text(
                  blocked.contains(id)
                      ? 'Blocked partner · ${peers.toList().indexOf(id) + 1}'
                      : names[id] ??
                            'Split partner · ${peers.toList().indexOf(id) + 1}',
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Partner options',
                  enabled: !busy,
                  onSelected: (choice) => _act('person', id, choice),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'block',
                      child: Text(blocked.contains(id) ? 'Unblock' : 'Block'),
                    ),
                    const PopupMenuItem(
                      value: 'report',
                      child: Text('Report person'),
                    ),
                  ],
                ),
              ),
            if (bills.isNotEmpty) const Divider(),
            for (final bill in bills)
              ListTile(
                title: Text(bill.title),
                subtitle: Text(
                  bill.createdAt.toLocal().toString().split(' ').first,
                ),
                trailing: IconButton(
                  tooltip: 'Report bill',
                  onPressed: busy
                      ? null
                      : () => _act('bill', bill.id, 'report'),
                  icon: const Icon(Icons.outlined_flag),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
