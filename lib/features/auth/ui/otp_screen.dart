import 'dart:async';
import 'dart:io' show Platform;

import 'package:drup/core/widgets/custom_button.dart';
import 'package:drup/di/notifiers.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/model/driver.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/resources/app_dimen.dart';
import 'package:drup/resources/app_strings.dart';
import 'package:drup/router/app_routes.dart';
import 'package:drup/network/api_exceptions.dart';
import 'package:drup/theme/app_style.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:otp_pin_field/otp_pin_field.dart';
import '../repository/auth_repository.dart';
import '../services/sms_code_reader.dart';
import '../model/auth.dart';
import '../provider/auth_notifier.dart';
import 'package:drup/utils/extension.dart';

class OTPScreen extends ConsumerStatefulWidget {
  final String phoneNumber;
  final GoogleData? googleData;
  final bool isGoogleSignIn;

  /// Reads the code from the text message on Android (spec 0008).
  final SmsCodeReader? smsReader;

  const OTPScreen({
    super.key,
    required this.phoneNumber,
    this.googleData,
    this.isGoogleSignIn = false,
    this.smsReader,
  });

  @override
  ConsumerState<OTPScreen> createState() => _OTPScreenState();
}

class _OTPScreenState extends ConsumerState<OTPScreen> {
  final _otpPinFieldController = GlobalKey<OtpPinFieldState>();
  String _otp = '';
  bool _isLoading = false;
  bool _isResending = false;
  late final SmsCodeReader _smsReader;
  StreamSubscription<String>? _smsCodes;

  @override
  void initState() {
    super.initState();
    _smsReader = widget.smsReader ?? SmsCodeReader.instance;
    _smsCodes = _smsReader.codes.listen(_onSmsCode);
    // The text may have landed while this screen was opening.
    final early = _smsReader.takePendingCode();
    if (early != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onSmsCode(early));
    }
  }

  @override
  void dispose() {
    _smsCodes?.cancel();
    // No consent prompt after the person has left this screen.
    unawaited(_smsReader.stop());
    super.dispose();
  }

  /// A code read from the SMS: put it in the boxes (replacing anything half
  /// typed) and check it, as if the sixth digit had just been typed. Ignored
  /// while a check is already running.
  void _onSmsCode(String code) {
    if (!mounted || _isLoading || code.length != 6) return;
    final field = _otpPinFieldController.currentState;
    if (field != null) {
      field.code = code;
      field.codeUpdated();
    }
    setState(() => _otp = code);
    _verifyOTP(code);
  }

  Future<void> _verifyOTP([String? otpCode]) async {
    final otp = otpCode ?? _otp;

    if (otp.length != 6) {
      _showError('Enter all 6 numbers from the text message.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      bool success;

      success = await ref
          .read(authNotifierProvider.notifier)
          .verifyOTP(widget.phoneNumber, otp);

      if (!success) {
        // Tell the person why (wrong, expired or used up code) and let them
        // type it again.
        if (mounted) {
          final error = ref.read(authNotifierProvider).error;
          _showError(_verifyErrorText(error));
          _otpPinFieldController.currentState?.clearOtp();
          setState(() => _otp = '');
        }
        return;
      }

      await Future.delayed(const Duration(milliseconds: 500));
      final driverNotifier = ref.read(driverNotifierProvider.notifier);
      await driverNotifier.fetchApplicationStatus();

      if (success && mounted) {
        final appStatus = ref.read(driverNotifierProvider).applicationStatus;
        final rawStatus = appStatus?['status'] as String?;
        final status = DriverApplicationStatus.fromString(rawStatus);
        // Fetch application status to determine driver/passenger
        await _navigateByRole(status);
        //////////////////////////////
      } else if (mounted) {
        final error = ref.read(authNotifierProvider).error;
        _showError(_verifyErrorText(error));
      }
    } catch (e) {
      if (mounted) {
        _showError(plainErrorMessage(e));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// Navigate based on user role — mirrors splash screen logic.
  Future<void> _navigateByRole(DriverApplicationStatus? status) async {
    final userRepo = ref.read(userRepositoryProvider);
    final isPassenger = status == null;

    if (isPassenger) {
      await ref.read(userNotifierProvider.notifier).loadUserProfile();
      if (!mounted) return;

      // cache user mode
      userRepo.storeUserMode(AppStrings.passengerMode);
      // Get the authenticated user from state
      final user = ref.read(authNotifierProvider).value;

      if (user != null) {
        if (!user.isProfileComplete) {
          if (mounted) context.go(AppRoutes.completeProfileRoute);
          return;
        }
      }

      if (mounted) {
        context.go(AppRoutes.homeRoute);
      }
      return;
    }

    final driverNotifier = ref.read(driverNotifierProvider.notifier);
    if (!mounted) return;

    // Sign in gives a passenger session. Switch to a driver session, as the
    // splash screen does, or the server refuses driver actions like going online.
    final switched = await driverNotifier.switchRole(AppStrings.driverRole);
    if (!mounted) return;
    if (!switched) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ref.read(driverNotifierProvider).errorMessage ??
                DriverNotifier.switchRoleRetryMessage,
          ),
        ),
      );
      context.go(AppRoutes.homeRoute);
      return;
    }

    userRepo.storeUserMode(AppStrings.driverMode);

    if (status == DriverApplicationStatus.approved ||
        status == DriverApplicationStatus.active) {
      await driverNotifier.loadDriverProfile();
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      // Already approved, so going straight to the map counts as seeing the
      // approval. Without this the next cold start showed the approval page.
      userRepo.storeDriverApprovalSeen(true);
      context.go(AppRoutes.driverHomeRoute);
    } else {
      if (mounted) context.go(AppRoutes.verifyDriverRoute);
    }
  }

  Future<void> _resendOTP() async {
    setState(() => _isResending = true);

    try {
      final authRepo = AuthRepository(smsReader: _smsReader);
      final result = await authRepo.signIn(
        SignInRequest(phoneNumber: widget.phoneNumber),
      );

      if (mounted) {
        if (result.success) {
          _showSuccess('We sent you a new code.');
          // Clear OTP field
          _otpPinFieldController.currentState?.clearOtp();
          setState(() {
            _otp = '';
          });
        } else {
          _showError(
            plainServerMessage(
              result.message,
              "We couldn't send a new code. Wait a moment and try again.",
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        _showError(plainErrorMessage(e));
      }
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  /// Plain words for a failed code check (spec 0004): the server's own words
  /// when they read well, else what to do next.
  String _verifyErrorText(Object? error) {
    const fallback =
        "That code didn't work. Check it and try again, or tap Resend.";
    if (error == null) return fallback;
    final text = error is String ? error : plainErrorMessage(error);
    return text == plainErrorFallback
        ? fallback
        : plainServerMessage(text, fallback);
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: context.colors.error),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: context.colors.success),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: Sizes.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Gap(20),
              Text(
                'Enter Code',
                style: TextStyles.t1.copyWith(fontSize: FontSizes.s20),
              ),
              const Gap(8),

              Text.rich(
                TextSpan(
                  text: 'We sent a verification code to ',
                  style: TextStyles.body1.copyWith(
                    fontSize: FontSizes.s16,
                    color: context.colors.textSecondary,
                  ),
                  children: [
                    TextSpan(
                      text: widget.phoneNumber,
                      style: TextStyles.body1.copyWith(
                        fontSize: FontSizes.s16,
                        fontWeight: FontWeight.w600,
                        color: context.colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const Gap(40),
              // OTP Input Field
              OtpPinField(
                key: _otpPinFieldController,
                // iOS: the one time code hint, so iOS offers the code from
                // Messages above the keyboard. Android stays off: the
                // package's own reader is replaced by SmsCodeReader.
                autoFillEnable: Platform.isIOS,
                textInputAction: TextInputAction.done,
                onSubmit: (text) {
                  _otp = text;
                  _verifyOTP(text);
                },
                onChange: (text) {
                  setState(() {
                    _otp = text;
                  });
                },
                maxLength: 6,
                showCursor: true,
                cursorColor: context.colors.info,
                cursorWidth: 2,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                otpPinFieldStyle: OtpPinFieldStyle(
                  defaultFieldBorderColor: context.colors.divider,
                  activeFieldBorderColor: context.colors.info,
                  filledFieldBorderColor: context.colors.info,
                  fieldBorderWidth: 1,
                  // The package defaults to black digits; follow the theme.
                  textStyle: TextStyle(
                    fontSize: 22.0,
                    color: context.colors.textPrimary,
                  ),
                  hintTextColor: context.colors.textHint,
                  fieldBorderRadius: Corners.c8,
                  fieldPadding: 8,
                ),
                otpPinFieldDecoration: OtpPinFieldDecoration.custom,
                fieldWidth: 50,
                fieldHeight: 60,
              ),
              const Gap(30),
              // Resend OTP
              Text.rich(
                TextSpan(
                  text: 'Didn\'t receive the code? ',
                  style: TextStyles.body2.copyWith(
                    fontSize: FontSizes.s16,
                    color: context.colors.textPrimary,
                  ),
                  children: [
                    if (!_isResending)
                      TextSpan(
                        text: 'Resend',
                        style: TextStyles.t1.copyWith(
                          color: context.colors.infoText,
                          fontSize: FontSizes.s16,
                        ),
                        recognizer: TapGestureRecognizer()
                          ..onTap = _isResending ? null : _resendOTP,
                      ),

                    WidgetSpan(
                      child: _isResending
                          ? Padding(
                              padding: const EdgeInsets.only(left: 8.0),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: context.colors.info,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),

              const Gap(40),
              // Verify Button
              CustomButton(
                text: 'Verify',
                onPressed: _verifyOTP,
                isLoading: _isLoading,
                textStyle: TextStyles.btnStyle.copyWith(
                  color: context.colors.onAccent,
                  fontSize: 16.0,
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
