import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:community_safety_app/core/utils/ph_phone_formatter.dart';

void main() {
  final formatter = PhMobileInputFormatter();

  TextEditingValue format(String input) => formatter.formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(
          text: input,
          selection: TextSelection.collapsed(offset: input.length),
        ),
      );

  group('PhMobileInputFormatter', () {
    test('formats 11-digit PH mobile number as 09XX-XXX-XXXX', () {
      expect(format('09171234567').text, '0917-123-4567');
      expect(format('0917').text, '0917');
      expect(format('09171').text, '0917-1');
      expect(format('09171234').text, '0917-123-4');
    });

    test('caps input at 11 digits', () {
      expect(format('091712345678999').text, '0917-123-4567');
    });

    test('strips non-digit characters', () {
      expect(format('09ab17-12c3 4567!').text, '0917-123-4567');
    });

    test('normalizes pasted +639XXXXXXXXX to 09XX-XXX-XXXX', () {
      expect(format('+639171234567').text, '0917-123-4567');
      expect(format('639981234567').text, '0998-123-4567');
    });
  });

  group('PhPhoneValidator', () {
    test('validateOptional passes when empty or whitespace', () {
      expect(PhPhoneValidator.validateOptional(null), isNull);
      expect(PhPhoneValidator.validateOptional(''), isNull);
      expect(PhPhoneValidator.validateOptional('   '), isNull);
    });

    test('accepts valid 11-digit 09 numbers (raw, formatted, or +63)', () {
      expect(PhPhoneValidator.validateOptional('09171234567'), isNull);
      expect(PhPhoneValidator.validateOptional('0917-123-4567'), isNull);
      expect(PhPhoneValidator.validateOptional('+639171234567'), isNull);
      expect(PhPhoneValidator.isValidMobile('0917-123-4567'), isTrue);
    });

    test('rejects invalid lengths and prefixes', () {
      expect(PhPhoneValidator.isValidMobile('0917123456'), isFalse); // 10 digits
      expect(PhPhoneValidator.isValidMobile('091712345678'), isFalse); // 12 digits
      expect(PhPhoneValidator.isValidMobile('08171234567'), isFalse); // wrong prefix
      expect(PhPhoneValidator.validateOptional('0917-123'), isNotNull);
    });
  });
}
