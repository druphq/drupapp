import 'dart:async';

import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/data/api/api_service.dart';
import 'package:drup/features/auth/model/auth.dart';
import 'package:drup/features/auth/provider/auth_notifier.dart';
import 'package:drup/features/auth/repository/auth_repository.dart';
import 'package:drup/features/auth/services/sms_code_reader.dart';
import 'package:drup/features/auth/ui/otp_screen.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:otp_pin_field/otp_pin_field.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_auth/smart_auth.dart';

/// Spec 0008: the sign in code fills itself in from the SMS on Android.
void main() {
  setUpAll(() async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();
  });

  group('SmsCodeReader', () {
    test('does nothing on iOS: no hash, no listener', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: false);

      expect(await reader.appHash(), isNull);
      reader.startZeroTap();
      reader.useOneTap();
      await reader.stop();
      expect(auth.calls, isEmpty);
    });

    test('works out the hash once and caches it', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);

      expect(await reader.appHash(), 'AbCdEfGh1+/');
      expect(await reader.appHash(), 'AbCdEfGh1+/');
      expect(auth.calls.where((c) => c == 'signature'), hasLength(1));
    });

    test('a zero tap code reaches whoever is listening (AC-1)', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      final codes = <String>[];
      reader.codes.listen(codes.add);

      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'Your DRUP verification code is: 482913.');
      await pumpEventQueue();

      expect(codes, ['482913']);
    });

    test('keeps a code that came before anyone listened, and hands it over once', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);

      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'code is: 111222');
      await pumpEventQueue();

      expect(reader.takePendingCode(), '111222');
      expect(reader.takePendingCode(), isNull);
    });

    test('switching to one tap ignores the old listener and reads the new one (AC-2, AC-6)', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      final codes = <String>[];
      reader.codes.listen(codes.add);

      reader.startZeroTap();
      final oldRetriever = auth.retriever!;
      reader.useOneTap();
      await pumpEventQueue();
      auth.smsArrives(oldRetriever, 'code is: 000000');
      auth.smsArrives(auth.consent, 'code is: 654321');
      await pumpEventQueue();

      expect(codes, ['654321']);
      expect(auth.calls, contains('removeRetriever'));
    });

    test('falls back to one tap when the retriever fails to start (AC-2)', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);

      reader.startZeroTap();
      auth.retriever!.complete(const SmartAuthResult.failure('no Play services'));
      await pumpEventQueue();

      expect(auth.calls, contains('consent'));
    });

    test('a text with no six digit code, Deny, or stop delivers nothing (AC-8, AC-9)', () async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      final codes = <String>[];
      reader.codes.listen(codes.add);

      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'Your ride is on its way');
      await pumpEventQueue();
      reader.useOneTap();
      await pumpEventQueue();
      auth.consent!.complete(const SmartAuthResult.canceled());
      await pumpEventQueue();
      reader.startZeroTap();
      final last = auth.retriever!;
      await reader.stop();
      auth.smsArrives(last, 'code is: 999999');
      await pumpEventQueue();

      expect(codes, isEmpty);
      expect(auth.calls, containsAll(['removeRetriever', 'removeConsent']));
    });
  });

  group('AuthRepository.signIn', () {
    test('sends the hash and stays on zero tap when the server added it', () async {
      final auth = _FakeSmartAuth();
      final api = _FakeApi(smsAutofill: true);
      final repo = AuthRepository(
        apiService: api,
        smsReader: SmsCodeReader(smartAuth: auth, isAndroid: true),
      );

      final result = await repo.signIn(
        const SignInRequest(phoneNumber: '+2348000000001'),
      );
      await pumpEventQueue();

      expect(result.data!.smsAutofill, isTrue);
      expect(api.sent!['appHash'], 'AbCdEfGh1+/');
      expect(auth.calls, contains('retriever'));
      expect(auth.calls, isNot(contains('consent')));
    });

    test('switches to one tap when the server did not add the hash (AC-4)', () async {
      final auth = _FakeSmartAuth();
      final repo = AuthRepository(
        apiService: _FakeApi(smsAutofill: false),
        smsReader: SmsCodeReader(smartAuth: auth, isAndroid: true),
      );

      await repo.signIn(const SignInRequest(phoneNumber: '+2348000000001'));
      await pumpEventQueue();

      expect(auth.calls, contains('consent'));
    });

    test('sends no hash on iOS, so the body is what it was before (AC-5)', () async {
      final api = _FakeApi(smsAutofill: false);
      final repo = AuthRepository(
        apiService: api,
        smsReader: SmsCodeReader(smartAuth: _FakeSmartAuth(), isAndroid: false),
      );

      await repo.signIn(const SignInRequest(phoneNumber: '+2348000000001'));

      expect(api.sent, {'phoneNumber': '+2348000000001'});
    });

    test('an older server with no smsAutofill field means one tap', () {
      final response = SignInResponse.fromJson({'phone': '+2348000000001'});
      expect(response.smsAutofill, isFalse);
    });
  });

  group('OTP screen', () {
    testWidgets('a code from the SMS fills the boxes and is checked at once (AC-1, AC-7)', (
      tester,
    ) async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      final checked = <String>[];
      final answer = Completer<bool>();
      await _pumpOtpScreen(tester, reader, checked, answer.future);

      // The person has typed three digits when the text arrives.
      await tester.enterText(find.byType(TextField), '123');
      await tester.pump();

      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'Your DRUP verification code is: 482913.');
      await tester.pump();
      await tester.pump();

      expect(checked, ['482913']);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '482913');

      // A second code while the check is running is ignored.
      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'code is: 111111');
      await tester.pump();
      expect(checked, ['482913']);

      answer.complete(false);
      await tester.pump();
      await _leave(tester);
    });

    testWidgets('a code that landed while the screen was opening is still used', (
      tester,
    ) async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      reader.startZeroTap();
      auth.smsArrives(auth.retriever, 'code is: 777888');
      await tester.pump();

      final checked = <String>[];
      await _pumpOtpScreen(tester, reader, checked);
      await tester.pump();

      expect(checked, ['777888']);
      await _leave(tester);
    });

    testWidgets('leaving the screen stops listening (AC-9)', (tester) async {
      final auth = _FakeSmartAuth();
      final reader = SmsCodeReader(smartAuth: auth, isAndroid: true);
      await _pumpOtpScreen(tester, reader, []);

      await _leave(tester);

      expect(auth.calls, containsAll(['removeRetriever', 'removeConsent']));
    });
  });
}

Future<void> _pumpOtpScreen(
  WidgetTester tester,
  SmsCodeReader reader,
  List<String> checked, [
  Future<bool>? answer,
]) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authNotifierProvider.overrideWith((ref) => _FakeAuthNotifier(ref, checked, answer)),
      ],
      child: MaterialApp(
        home: OTPScreen(phoneNumber: '+2348000000001', smsReader: reader),
      ),
    ),
  );
  await tester.pump();
  expect(find.byType(OtpPinField), findsOneWidget);
}

Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

/// Records each code checked and says it was wrong, so the screen stays put.
class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(super.ref, this.checked, [this.answer]);
  final List<String> checked;

  /// When given, the check waits for it (so the test can look at the boxes
  /// while the check is running).
  final Future<bool>? answer;

  @override
  Future<bool> verifyOTP(String phone, String otp) async {
    checked.add(otp);
    return answer ?? false;
  }
}

class _FakeApi extends ApiService {
  _FakeApi({required this.smsAutofill});
  final bool smsAutofill;
  Map<String, dynamic>? sent;

  @override
  Future<ApiResponse<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
  }) async {
    sent = Map<String, dynamic>.from(data as Map);
    return ApiResponse.success(
      data: {
        'data': {
          'message': 'OTP sent successfully',
          'phone': sent!['phoneNumber'],
          'smsAutofill': smsAutofill,
        },
      } as T,
    );
  }
}

/// Stands in for Google's SMS APIs: each listener is a completer the test
/// finishes when a text "arrives". Starting one listener cancels the other,
/// as smart_auth does.
class _FakeSmartAuth implements SmartAuth {
  final calls = <String>[];
  Completer<SmartAuthResult<SmartAuthSms>>? retriever;
  Completer<SmartAuthResult<SmartAuthSms>>? consent;

  void smsArrives(Completer<SmartAuthResult<SmartAuthSms>>? listener, String sms) {
    if (listener == null || listener.isCompleted) return;
    listener.complete(
      SmartAuthResult.success(
        SmartAuthSms.fromSms(sms, SmsCodeReader.codeMatcher),
      ),
    );
  }

  void _cancel(Completer<SmartAuthResult<SmartAuthSms>>? listener) {
    if (listener != null && !listener.isCompleted) {
      listener.complete(const SmartAuthResult.canceled());
    }
  }

  @override
  Future<SmartAuthResult<String>> getAppSignature() async {
    calls.add('signature');
    return const SmartAuthResult.success('AbCdEfGh1+/');
  }

  @override
  Future<SmartAuthResult<SmartAuthSms>> getSmsWithRetrieverApi({
    String matcher = r'\d{4,8}',
  }) {
    calls.add('retriever');
    _cancel(retriever);
    _cancel(consent);
    retriever = Completer();
    return retriever!.future;
  }

  @override
  Future<SmartAuthResult<SmartAuthSms>> getSmsWithUserConsentApi({
    String matcher = r'\d{4,8}',
    String? senderPhoneNumber,
  }) {
    calls.add('consent');
    _cancel(retriever);
    _cancel(consent);
    consent = Completer();
    return consent!.future;
  }

  @override
  Future<SmartAuthResult<void>> removeSmsRetrieverApiListener() async {
    calls.add('removeRetriever');
    _cancel(retriever);
    return const SmartAuthResult.success(null);
  }

  @override
  Future<SmartAuthResult<void>> removeUserConsentApiListener() async {
    calls.add('removeConsent');
    _cancel(consent);
    return const SmartAuthResult.success(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
