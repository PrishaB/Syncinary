import 'package:flutter/material.dart';
import '../../models/group.dart';
import '../../services/group_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/success_overlay.dart';

/// Returns true if admin status was transferred.
Future<bool> showTransferAdminDialog(
  BuildContext context,
  Group group,
  GroupService service,
) async {
  final result = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (dialogContext) =>
        _TransferAdminDialog(group: group, service: service),
  );
  return result ?? false;
}

class _TransferAdminDialog extends StatefulWidget {
  const _TransferAdminDialog({required this.group, required this.service});

  final Group group;
  final GroupService service;

  @override
  State<_TransferAdminDialog> createState() => _TransferAdminDialogState();
}

class _TransferAdminDialogState extends State<_TransferAdminDialog> {
  GroupMember? _selected;
  bool _busy = false;
  String? _error;

  /// Set once a transfer fails because the current user isn't an admin any
  /// more; there is nothing left to retry, so Confirm stays disabled.
  bool _notAdmin = false;

  /// Members found to have left since the dialog opened. [widget.group] is a
  /// snapshot, so they're hidden here rather than offered again.
  final Set<String> _gone = {};

  Future<void> _confirm() async {
    final selected = _selected;
    if (selected == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.transferAdmin(widget.group, selected);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      await showSuccessOverlay(
        context,
        '${selected.username} is now the admin',
      );
    } on MemberNotFoundException catch (e) {
      if (mounted) {
        setState(() {
          _gone.add(selected.id);
          _selected = null;
          _error =
              '${e.username} is no longer in this group. Choose someone else.';
        });
      }
    } on NotAdminException {
      if (mounted) {
        setState(() {
          _notAdmin = true;
          _error = "You're no longer an admin of this group.";
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final others = widget.group.members
        .where(
          (m) => m.id != widget.service.currentUserId && !_gone.contains(m.id),
        )
        .toList();

    return Dialog(
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 480),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: AppDecorations.glassCard(context, radius: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Transfer Admin Status to...',
                textAlign: TextAlign.center,
                style: AppTextStyles.of(context).title,
              ),
              const SizedBox(height: 18),
              if (others.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No other members to transfer to.',
                    style: AppTextStyles.of(
                      context,
                    ).body.copyWith(color: AppColors.of(context).textSecondary),
                  ),
                )
              else
                ...others.map((member) {
                  final isSelected = _selected?.id == member.id;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: isSelected
                          ? AppColors.of(
                              context,
                            ).accentStart.withValues(alpha: 0.18)
                          : AppColors.of(context).surfaceLight,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() => _selected = member),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor: AppColors.of(
                                  context,
                                ).surfaceLight,
                                child: Text(
                                  member.username.isNotEmpty
                                      ? member.username[0].toUpperCase()
                                      : '?',
                                  style: TextStyle(
                                    color: AppColors.of(context).textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  member.username,
                                  style: AppTextStyles.of(context).body,
                                ),
                              ),
                              if (isSelected)
                                Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.of(context).textPrimary,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.of(
                    context,
                  ).caption.copyWith(color: AppColors.of(context).error),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    backgroundColor: AppColors.of(context).accentStart,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: _selected == null || _busy || _notAdmin
                      ? null
                      : _confirm,
                  child: const Text('Confirm Selection'),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(
                  'Cancel',
                  style: AppTextStyles.of(
                    context,
                  ).button.copyWith(color: AppColors.of(context).textSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
