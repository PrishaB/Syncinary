import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../pages/login_page.dart';
import '../services/account_service.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import 'delete_account_dialog.dart';

/// Opens the shared account settings panel from any app bar.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, this.service});

  final AccountService? service;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Settings',
      icon: Icon(
        Icons.settings_outlined,
        color: AppColors.of(context).textMuted,
      ),
      onPressed: () => showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (context, animation, secondaryAnimation) => Align(
          alignment: Alignment.centerRight,
          child: SettingsPanel(service: service),
        ),
        transitionBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          );
        },
      ),
    );
  }
}

class SettingsPanel extends StatefulWidget {
  const SettingsPanel({super.key, this.service});

  final AccountService? service;

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late final AccountService _service = widget.service ?? AccountService();
  bool _sending = false;
  bool _confirmingDeletion = false;
  String? _message;
  bool _failed = false;

  Future<void> _resetPassword() async {
    setState(() {
      _sending = true;
      _message = null;
      _failed = false;
    });
    try {
      await _service.sendPasswordResetEmail();
      if (!mounted) return;
      setState(
        () => _message =
            'Password reset email sent. Check your inbox to choose a new password.',
      );
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _message = switch (error.code) {
          'missing-email' => 'Please sign in with an email account first.',
          'too-many-requests' => 'Too many requests. Please try again later.',
          'network-request-failed' =>
            'Check your internet connection and try again.',
          _ => 'Could not send the reset email. Please try again.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _message = 'Could not send the reset email. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteAccount() async {
    if (_sending || _confirmingDeletion) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    setState(() => _confirmingDeletion = true);
    try {
      final deleted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => DeleteAccountDialog(service: _service),
      );
      if (deleted != true || !navigator.mounted) return;
      // Settings can open above any trip/search route. Remove every old route,
      // including the settings overlay, so Back cannot reopen the account.
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => LoginPage(auth: _service.auth)),
        (_) => false,
      );
    } finally {
      if (mounted) setState(() => _confirmingDeletion = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeController = ThemeScope.maybeOf(context);
    return Drawer(
      width: 360,
      backgroundColor: AppColors.of(context).surface,
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Settings',
                    style: AppTextStyles.of(context).title,
                  ),
                ),
                IconButton(
                  tooltip: 'Close settings',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Appearance', style: AppTextStyles.of(context).subtitle),
            const SizedBox(height: 12),
            SegmentedButton<ThemeMode>(
              direction: MediaQuery.textScalerOf(context).scale(14) > 20
                  ? Axis.vertical
                  : Axis.horizontal,
              segments: const [
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Dark'),
                ),
              ],
              selected: {
                themeController?.mode ??
                    (Theme.of(context).brightness == Brightness.dark
                        ? ThemeMode.dark
                        : ThemeMode.light),
              },
              onSelectionChanged:
                  themeController == null || themeController.saving
                  ? null
                  : (selection) => themeController.setMode(selection.single),
            ),
            const SizedBox(height: 8),
            Text(
              'Saved on this device',
              style: AppTextStyles.of(context).caption,
            ),
            if (themeController?.error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: AppTextStyles.of(
                      context,
                    ).body.copyWith(color: AppColors.of(context).error),
                  ),
                ),
              ),
            const SizedBox(height: 24),
            Text('Account', style: AppTextStyles.of(context).subtitle),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock_outline_rounded),
              title: const Text('Change password'),
              subtitle: Text(
                _sending
                    ? 'Sending reset email...'
                    : 'Send a password reset email',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _sending || _confirmingDeletion ? null : _resetPassword,
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _message!,
                    style: AppTextStyles.of(context).body.copyWith(
                      color: _failed
                          ? AppColors.of(context).error
                          : AppColors.of(context).textPrimary,
                    ),
                  ),
                ),
              ),
            Divider(color: AppColors.of(context).border),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.person_off_outlined,
                color: AppColors.of(context).error,
              ),
              title: Text(
                'Delete account',
                style: TextStyle(color: AppColors.of(context).error),
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: AppColors.of(context).error,
              ),
              onTap: _sending || _confirmingDeletion ? null : _deleteAccount,
            ),
          ],
        ),
      ),
    );
  }
}
