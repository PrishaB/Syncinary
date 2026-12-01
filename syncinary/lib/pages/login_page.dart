import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/group_service.dart';
import '../services/google_auth_service.dart';
import '../widgets/google_sign_in_button.dart';
import '../theme/app_theme.dart';
import 'groups/my_groups_page.dart';
import 'signup_page.dart';
import 'verify_email_page.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// ─────────────────────────────────────────────────────────
/// LoginPage — Email / Password authentication via Firebase
/// Uses the "Midnight Voyage" design system.
/// ─────────────────────────────────────────────────────────
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.auth, this.groupService, this.firestore});

  /// Optional [FirebaseAuth] instance for dependency injection (testing).
  /// Falls back to [FirebaseAuth.instance] when null.
  final FirebaseAuth? auth;

  final FirebaseFirestore? firestore;

  /// Passed through to [MyGroupsPage] on successful sign-in, so tests can
  /// supply a fake instead of the real Firestore/Auth singletons.
  final GroupService? groupService;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;
  String _appVersion = '';

  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();

    _loadAppVersion();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(
          CurvedAnimation(parent: _fadeController, curve: Curves.easeOutCubic),
        );
    _fadeController.forward();
  }

  // VERSION TRACKING
  Future<void> _loadAppVersion() async {
    final packageInfo = await PackageInfo.fromPlatform();

    if (!mounted) return;

    setState(() {
      _appVersion = packageInfo.version;
    });
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ── Firebase sign-in ────────────────────────────────────
  Future<void> _signIn() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final credential = await (widget.auth ?? FirebaseAuth.instance)
          .signInWithEmailAndPassword(
            email: _emailController.text.trim().toLowerCase(),
            password: _passwordController.text,
          );
      final user = credential.user;
      if (user != null) await _ensureUserProfile(user);

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => user?.emailVerified == true
              ? MyGroupsPage(service: widget.groupService)
              : VerifyEmailPage(
                  auth: widget.auth,
                  groupService: widget.groupService,
                ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _friendlyError(e.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'An unexpected error occurred. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final user = await GoogleAuthService(
        auth: widget.auth,
        firestore: widget.firestore,
      ).signIn();
      if (!mounted || user == null) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => user.emailVerified
              ? MyGroupsPage(service: widget.groupService)
              : VerifyEmailPage(
                  auth: widget.auth,
                  groupService: widget.groupService,
                ),
        ),
      );
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        setState(() => _errorMessage = googleSignInError(error.code));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = googleSignInError('unknown'));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Backfills the `users/{uid}` profile doc for accounts created before it
  /// existed (e.g. seeded directly in the Firebase Auth console) — without
  /// it, the Group flow can't find this account when someone invites them
  /// by email. Leaves an existing doc untouched.
  Future<void> _ensureUserProfile(User user) async {
    try {
      final ref = (widget.firestore ?? FirebaseFirestore.instance)
          .collection('users')
          .doc(user.uid);
      final doc = await ref.get();
      if (doc.exists) return;
      final email = (user.email ?? '').trim().toLowerCase();
      await ref.set({
        'username': user.displayName?.trim().isNotEmpty == true
            ? user.displayName!.trim()
            : email.split('@').first,
        'email': email,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      if (!mounted) return;
      // Non-fatal: worst case the invite-by-email lookup won't find this
      // account until they sign up fresh or an admin adds the doc manually.
    }
  }

  void _signUp() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => SignUpPage(
          auth: widget.auth,
          firestore: widget.firestore,
          groupService: widget.groupService,
        ),
      ),
    );
  }

  // ── Firebase password reset ─────────────────────────────
  Future<void> _resetPassword() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    if (email.isEmpty ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() {
        _errorMessage =
            'Please enter a valid email address to reset your password.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await (widget.auth ?? FirebaseAuth.instance).sendPasswordResetEmail(
        email: email,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Password reset link sent! Check your email.',
            style: TextStyle(color: AppColors.of(context).background),
          ),
          backgroundColor: AppColors.of(context).success,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _friendlyResetError(e.code);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'An unexpected error occurred. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _friendlyResetError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      default:
        return 'Failed to send reset email. Please try again.';
    }
  }

  String _friendlyError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'invalid-credential':
        return 'Invalid email or password.';
      default:
        return 'Sign-in failed. Please check your credentials.';
    }
  }

  // ── UI ──────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: AppColors.of(context).backgroundGradient,
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // ── Logo / branding ────────────────
                      _buildBranding(),
                      const SizedBox(height: 28),

                      // ── Login card ─────────────────────
                      _buildLoginCard(),

                      // VERSION TRACKING
                      const SizedBox(height: 16),

                      if (_appVersion.isNotEmpty)
                        Text(
                          'Version $_appVersion',
                          style: AppTextStyles.of(context).caption.copyWith(
                            color: AppColors.of(context).textMuted,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBranding() {
    return Column(
      children: [
        // Animated icon orb
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: AppColors.of(context).brandGradient,
            boxShadow: [
              BoxShadow(
                color: AppColors.of(
                  context,
                ).accentStart.withValues(alpha: 0.12),
                blurRadius: 32,
                spreadRadius: 0,
              ),
            ],
          ),
          child: const Icon(
            Icons.flight_takeoff_rounded,
            color: Colors.white,
            size: 36,
          ),
        ),
        const SizedBox(height: 24),

        // App name
        Text(
          'Syncinary',
          style: TextStyle(
            fontSize: 36,
            fontWeight: FontWeight.w800,
            color: AppColors.of(context).textPrimary,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Plan your journey, together.',
          style: AppTextStyles.of(context).subtitle.copyWith(
            color: AppColors.of(context).textMuted,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _buildLoginCard() {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 440),
      decoration: AppDecorations.glassCard(context, radius: 20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Title
              Text(
                'Welcome back',
                style: AppTextStyles.of(context).title,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Sign in to continue',
                style: AppTextStyles.of(context).caption.copyWith(fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),

              // ── Error banner ───────────────────
              if (_errorMessage != null) ...[
                _buildErrorBanner(),
                const SizedBox(height: 16),
              ],

              if (kIsWeb)
                GoogleSignInButton(
                  onPressed: _isLoading ? null : _signInWithGoogle,
                ),

              // ── Email field ────────────────────
              TextFormField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                style: AppTextStyles.of(context).body,
                decoration: AppDecorations.inputDecoration(
                  context,
                  label: 'Email',
                  prefixIcon: Icons.email_outlined,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter your email';
                  }
                  if (!RegExp(
                    r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
                  ).hasMatch(value.trim())) {
                    return 'Please enter a valid email';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

              // ── Password field ─────────────────
              TextFormField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                textInputAction: TextInputAction.done,
                style: AppTextStyles.of(context).body,
                decoration:
                    AppDecorations.inputDecoration(
                      context,
                      label: 'Password',
                      prefixIcon: Icons.lock_outline_rounded,
                    ).copyWith(
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                          color: AppColors.of(context).textMuted,
                          size: 20,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your password';
                  }
                  if (value.length < 8) {
                    return 'Password must be at least 8 characters';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _signIn(),
              ),
              const SizedBox(height: 8),

              // ── Forgot Password link ────────────
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _isLoading ? null : _resetPassword,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'Forgot Password?',
                    style: AppTextStyles.of(context).caption.copyWith(
                      color: AppColors.of(context).accentEnd,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // ── Sign In button ─────────────────
              GradientButton(
                onPressed: _isLoading ? null : _signIn,
                label: 'Sign In',
                isLoading: _isLoading,
              ),

              const SizedBox(height: 20),

              OutlinedButton(
                onPressed: _isLoading ? null : _signUp,
                child: const Text('Sign Up'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.of(context).error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.of(context).error.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.error_outline_rounded,
            color: AppColors.of(context).error,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage!,
              style: AppTextStyles.of(context).caption.copyWith(
                color: AppColors.of(context).error,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
