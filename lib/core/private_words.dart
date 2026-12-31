// lib/core/private_words.dart

final _words = RegExp(
    r'\b(otp|o\s?t\s?p|password|passcode|pin|m\s?pin|cvv|bank|account|ifsc|upi|'
    r'card|aadhaa?r)\b|ओटीपी|पासवर्ड|पिन|बैंक|खाता|अकाउंट|कार्ड|आधार',
    caseSensitive: false);
final _digits = RegExp(r'[0-9०-९](?:[\s,.\-]*[0-9०-९]){3}');

/// Words that must never be saved, not even on the phone: anything about an
/// OTP, password, bank or card, or with four or more digits in a row.
bool isPrivate(String text) => _words.hasMatch(text) || _digits.hasMatch(text);
