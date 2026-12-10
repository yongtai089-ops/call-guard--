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

  group('authMessage', () {
    test('provides a safe Japanese message for invalid credentials', () {
      expect(
        authMessage(AuthException('Invalid login credentials')),
        'メールアドレスまたはパスワードが違います。',
      );
    });
  });
}
