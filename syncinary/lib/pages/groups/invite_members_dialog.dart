import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/group.dart';
import '../../services/group_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/success_overlay.dart';

Future<void> showInviteMembersDialog(
  BuildContext context,
  Group group,
  GroupService service,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (dialogContext) =>
        _InviteMembersDialog(group: group, service: service),
  );
}

class _InviteMembersDialog extends StatefulWidget {
  const _InviteMembersDialog({required this.group, required this.service});

  final Group group;
  final GroupService service;

  @override
  State<_InviteMembersDialog> createState() => _InviteMembersDialogState();
}

class _InviteMembersDialogState extends State<_InviteMembersDialog> {
  final _emailController = TextEditingController();
  GroupRole _inviteRole = GroupRole.user;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  /// Only admins may invite someone as an admin; other members always invite
  /// regular users, and don't see the role picker.
  bool get _canInviteAdmins => widget.service.isAdmin(widget.group);

  Future<void> _sendInvite() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final role = _canInviteAdmins ? _inviteRole : GroupRole.user;
      final name = await widget.service.inviteMemberByEmail(
        widget.group,
        email,
        role,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      await showSuccessOverlay(
        context,
        'Invite sent. $name will see it under Join Group.',
      );
    } on UserNotFoundException {
      if (mounted) {
        setState(() => _error = 'No Syncinary account found for that email.');
      }
    } on NotAdminException {
      if (mounted) {
        setState(
          () => _error = 'Only an admin can invite someone as an admin.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Invite code copied')));
  }

  @override
  Widget build(BuildContext context) {
    final code = widget.group.inviteCode;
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
              Text('Invite Members', style: AppTextStyles.of(context).title),
              const SizedBox(height: 18),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                style: AppTextStyles.of(context).body,
                decoration: InputDecoration(
                  hintText: 'Add User by Email',
                  hintStyle: TextStyle(
                    color: AppColors.of(context).textSecondary,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: AppColors.of(context).textSecondary,
                  ),
                  filled: true,
                  fillColor: AppColors.of(context).surfaceLight,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _error!,
                    style: AppTextStyles.of(
                      context,
                    ).caption.copyWith(color: AppColors.of(context).error),
                  ),
                ),
              ],
              if (code != null) ...[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.of(context).surfaceLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Share this code: $code',
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.of(context).caption,
                        ),
                      ),
                      IconButton(
                        onPressed: () => _copyCode(code),
                        tooltip: 'Copy invite code',
                        icon: const Icon(Icons.copy_rounded, size: 20),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Friends enter the code under Join Group.',
                    style: AppTextStyles.of(context).caption,
                  ),
                ),
              ],
              if (_canInviteAdmins) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<GroupRole>(
                  initialValue: _inviteRole,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Member role'),
                  dropdownColor: AppColors.of(context).surface,
                  items: const [
                    DropdownMenuItem(
                      value: GroupRole.user,
                      child: Text('User'),
                    ),
                    DropdownMenuItem(
                      value: GroupRole.admin,
                      child: Text('Admin'),
                    ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _inviteRole = value);
                          }
                        },
                ),
              ],
              const SizedBox(height: 24),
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
                  onPressed: _busy ? null : _sendInvite,
                  child: const Text('Send Invite'),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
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
