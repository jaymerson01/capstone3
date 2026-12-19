import 'package:flutter/services.dart';

/// Formats Philippine mobile numbers into `09XX-XXX-XXXX` (max 11 digits).
///
/// Strips non-digit characters and gracefully normalizes pasted international
/// `+639XXXXXXXXX` / `639XXXXXXXXX` numbers into `09XX-XXX-XXXX`.
class PhMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');

    // Normalize leading 639... (e.g., pasted +639171234567) to 09...
    if (digits.startsWith('639')) {
      digits = '0${digits.substring(2)}';
    }

    if (digits.length > 11) {
      digits = digits.substring(0, 11);
    }

    final formatted = formatDigits(digits);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }

  /// Formats a digit string as `09XX-XXX-XXXX`.
  static String formatDigits(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 4 || i == 7) {
        buffer.write('-');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

/// Validation helpers for Philippine 11-digit mobile numbers (`09XXXXXXXXX`).
class PhPhoneValidator {
  const PhPhoneValidator._();

  static final RegExp _mobileRegex = RegExp(r'^09\d{9}$');

  /// Extracts digits only, normalizing a 12-digit `639XXXXXXXXX` string to
  /// `09XXXXXXXXX`.
  static String digitsOnly(String input) {
    var digits = input.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 12 && digits.startsWith('639')) {
      digits = '0${digits.substring(2)}';
    }
    return digits;
  }

  /// Returns true if [input] represents a valid 11-digit PH mobile number.
  static bool isValidMobile(String input) {
    return _mobileRegex.hasMatch(digitsOnly(input));
  }

  /// Formats an existing raw phone string for display/prefill if it looks like
  /// a PH mobile number; otherwise returns the trimmed original string.
  static String formatIfMobile(String? input) {
    if (input == null || input.trim().isEmpty) return '';
    final digits = digitsOnly(input);
    if (digits.startsWith('09') && digits.length <= 11) {
      return PhMobileInputFormatter.formatDigits(digits);
    }
    return input.trim();
  }

  /// Validates an optional phone field: empty passes; non-empty must match
  /// `09XXXXXXXXX`.
  static String? validateOptional(
    String? value, {
    String? invalidMessage,
  }) {
    if (value == null || value.trim().isEmpty) return null;
    if (!isValidMobile(value)) {
      return invalidMessage ??
          'Enter a valid 11-digit PH mobile number (e.g. 0917-123-4567).';
    }
    return null;
  }

  /// Validates a required phone field: must be non-empty and match
  /// `09XXXXXXXXX`.
  static String? validateRequired(
    String? value, {
    String? emptyMessage,
    String? invalidMessage,
  }) {
    if (value == null || value.trim().isEmpty) {
      return emptyMessage ?? 'Please enter a mobile number.';
    }
    if (!isValidMobile(value)) {
      return invalidMessage ??
          'Enter a valid 11-digit PH mobile number (e.g. 0917-123-4567).';
    }
    return null;
  }
}
