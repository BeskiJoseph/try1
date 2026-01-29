import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

class OtpService {
  static final FirebaseFunctions _functions = FirebaseFunctions.instance;

  /// Sends an email OTP to the specified email address.
  /// Throws a [FirebaseFunctionsException] if the call fails.
  static Future<void> sendOtp(String email) async {
    try {
      final HttpsCallable callable = _functions.httpsCallable('sendEmailOtp');
      final result = await callable.call(<String, dynamic>{
        'email': email,
      });
      debugPrint("sendOtp Result: ${result.data}");
    } on FirebaseFunctionsException catch (e) {
      debugPrint('FirebaseFunctionsException: ${e.code}\n${e.message}');
      throw _handleFunctionsError(e);
    } catch (e) {
      debugPrint('Generic Error in sendOtp: $e');
      throw Exception('Failed to send OTP. Please try again.');
    }
  }

  /// Verifies the OTP for the specified email address.
  /// Throws a [FirebaseFunctionsException] if verification fails.
  static Future<void> verifyOtp(String email, String otp) async {
    try {
      final HttpsCallable callable = _functions.httpsCallable('verifyEmailOtp');
      final result = await callable.call(<String, dynamic>{
        'email': email,
        'otp': otp,
      });
      debugPrint("verifyOtp Result: ${result.data}");
    } on FirebaseFunctionsException catch (e) {
      debugPrint('FirebaseFunctionsException: ${e.code}\n${e.message}');
      throw _handleFunctionsError(e);
    } catch (e) {
      debugPrint('Generic Error in verifyOtp: $e');
      throw Exception('Failed to verify OTP. Please check the code.');
    }
  }

  /// Helper to map Cloud Function errors to user-friendly messages
  static Exception _handleFunctionsError(FirebaseFunctionsException e) {
    switch (e.code) {
      case 'invalid-argument':
        return Exception('Invalid email or OTP format.');
      case 'not-found':
        return Exception('No OTP request found. Please request a code first.');
      case 'resource-exhausted':
        return Exception('Too many attempts or requests. Please wait.');
      case 'deadline-exceeded':
        return Exception('OTP has expired. Please request a new one.');
      case 'unauthenticated':
        return Exception('Invalid OTP. Please try again.');
        case 'unavailable':
        return Exception('Service unavailable. Check your internet connection.');
      default:
        return Exception('An error occurred: ${e.message ?? "Unknown error"}');
    }
  }
}
