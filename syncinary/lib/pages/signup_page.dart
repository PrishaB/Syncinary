import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';
import '../services/google_auth_service.dart';
import '../services/group_service.dart';
import '../widgets/google_sign_in_button.dart';
import 'groups/my_groups_page.dart';
import 'login_page.dart';
import 'verify_email_page.dart';

/// ─────────────────────────────────────────────────────────
/// SignUpPage — Email / Password authentication via Firebase
/// Uses the "Midnight Voyage" design system.
/// ─────────────────────────────────────────────────────────
class SignUpPage extends StatefulWidget {
  const SignUpPage({super.key, this.auth, this.firestore, this.groupService});

  /// Optional [FirebaseAuth] instance for dependency injection (testing).
  /// Falls back to [FirebaseAuth.instance] when null.
  final FirebaseAuth? auth;

  /// Optional database for offline tests; defaults to the Firebase instance.
  final FirebaseFirestore? firestore;

  final GroupService? groupService;

  @override
  State<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends State<SignUpPage>
    with SingleTickerProviderStateMixin {
  static const _passwordRequirements =
      'Use at least 8 characters, including a lowercase letter, a number, '
      'and a special character (e.g. !@#).';
  // Match Firebase Authentication's non-alphanumeric character requirement.
  static const _specialCharacters = r'''^$*.[]{}()?"!@#%&/\,><':;|_~`''';

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  late final AnimationController _fadeController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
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

  @override
  void dispose() {
    _fadeController.dispose();
    _emailController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ── Firebase sign-up ────────────────────────────────────
  Future<void> _signUp() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final name = _nameController.text.trim();
      final email = _emailController.text.trim().toLowerCase();

      final credential = await (widget.auth ?? FirebaseAuth.instance)
          .createUserWithEmailAndPassword(
            email: email,
            password: _passwordController.text,
          );
      final user = credential.user;
      if (user != null) {
        await user.updateDisplayName(name);
        await (widget.firestore ?? FirebaseFirestore.instance)
            .collection('users')
            .doc(user.uid)
            .set({
              'username': name,
              'email': email.toLowerCase(),
              'createdAt': FieldValue.serverTimestamp(),
            });
      }

      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => VerifyEmailPage(
            auth: widget.auth,
            sendOnOpen: true,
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

  String _friendlyError(String code) {
    switch (code) {
      case 'weak-password':
      case 'password-does-not-meet-requirements':
        return 'Password does not meet the requirements. $_passwordRequirements';
      case 'email-already-in-use':
        return 'This email address is already registered.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      default:
        return 'Sign-up failed. Please try again.';
    }
  }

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
                'Welcome!',
                style: AppTextStyles.of(context).title,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Sign up to continue',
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

              // ── Name field ────────────────────
              TextFormField(
                controller: _nameController,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                style: AppTextStyles.of(context).body,
                decoration: AppDecorations.inputDecoration(
                  context,
                  label: 'Full Name',
                  prefixIcon: Icons.person_outline_rounded,
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter your name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),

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
                      helperText: _passwordRequirements,
                      helperMaxLines: 4,
                      errorMaxLines: 3,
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
                  if (!RegExp(r'[a-z]').hasMatch(value)) {
                    return 'Password must include a lowercase letter';
                  }
                  if (!RegExp(r'[0-9]').hasMatch(value)) {
                    return 'Password must include a number';
                  }
                  if (!value.split('').any(_specialCharacters.contains)) {
                    return 'Password must include a special character (e.g. !@#)';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _signUp(),
              ),
              const SizedBox(height: 28),

              // ── Sign Up button ─────────────────
              GradientButton(
                onPressed: _isLoading ? null : _signUp,
                label: 'Sign Up',
                isLoading: _isLoading,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _isLoading
                    ? null
                    : () => Navigator.of(context).pushReplacement(
                        MaterialPageRoute(
                          builder: (_) => LoginPage(
                            auth: widget.auth,
                            firestore: widget.firestore,
                            groupService: widget.groupService,
                          ),
                        ),
                      ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.of(context).accentEnd,
                ),
                child: const Text(
                  'Already have an account? Sign In',
                  textAlign: TextAlign.center,
                ),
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
