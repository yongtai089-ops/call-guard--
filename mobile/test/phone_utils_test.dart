import 'package:flutter_test/flutter_test.dart';
import 'package:call_guard/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('normalizePhone', () {
    test('removes spaces, hyphens and plus signs', () {
      expect(normalizePhone('+81 90-1234-5678'), '09012345678');
      expect(normalizePhone('+81 (0)90-1234-5678'), '09012345678');
      expect(normalizePhone('0081 3-1234-5678'), '0312345678');
    });

    test('keeps digits only', () {
      expect(normalizePhone('(03) 1234-5678'), '0312345678');
    });

    test('returns empty for non-numeric input', () {
      expect(normalizePhone('abc-+-()'), '');
    });
  });

  group('phoneSearchVariants', () {
    test('searches both domestic and +81 stored formats', () {
      expect(phoneSearchVariants('09012345678'), ['09012345678', '819012345678', '8109012345678', '00819012345678', '008109012345678']);
    });

    test('does not add a Japanese country prefix to unrelated input', () {
      expect(phoneSearchVariants('12345678'), ['12345678']);
    });
  });

  group('authMessage', () {
    test('provides a safe Japanese message for invalid credentials', () {
      expect(
        authMessage(AuthException('Invalid login credentials')),
        'メールアドレスまたはパスワードが違います。',
      );
    });
  });
}
