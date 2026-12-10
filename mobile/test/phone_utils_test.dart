import 'package:flutter_test/flutter_test.dart';
import 'package:call_guard/main.dart';
import 'package:call_guard/subscription_panel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('moderation error classification', () {
    test('recognizes PostgREST permission and RLS errors', () {
      expect(
        isModerationPermissionError(
          PostgrestException(message: 'permission denied', code: '42501'),
        ),
        isTrue,
      );
      expect(
        isModerationPermissionError(
          PostgrestException(message: 'other database error', code: '23505'),
        ),
        isFalse,
      );
      expect(isModerationPermissionError(Exception('network error')), isFalse);
    });
  });

  group('subscription pricing validation', () {
    test('accepts exactly 30 free days followed by monthly recurring price', () {
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 2,
          firstPriceAmountMicros: 0,
          firstBillingPeriod: 'P30D',
          recurringPriceAmountMicros: 680000000,
          recurringBillingPeriod: 'P1M',
        ),
        isTrue,
      );
    });

    test('rejects trial offers with extra pricing phases', () {
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 3,
          firstPriceAmountMicros: 0,
          firstBillingPeriod: 'P30D',
          recurringPriceAmountMicros: 680000000,
          recurringBillingPeriod: 'P1M',
        ),
        isFalse,
      );
    });

    test('rejects a trial with an incorrect free period or recurring period', () {
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 2,
          firstPriceAmountMicros: 0,
          firstBillingPeriod: 'P7D',
          recurringPriceAmountMicros: 680000000,
          recurringBillingPeriod: 'P1M',
        ),
        isFalse,
      );
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 2,
          firstPriceAmountMicros: 0,
          firstBillingPeriod: 'P30D',
          recurringPriceAmountMicros: 680000000,
          recurringBillingPeriod: 'P3M',
        ),
        isFalse,
      );
    });

    test('rejects a trial when the first phase is not free or the recurring phase is zero', () {
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 2,
          firstPriceAmountMicros: 1000000,
          firstBillingPeriod: 'P30D',
          recurringPriceAmountMicros: 680000000,
          recurringBillingPeriod: 'P1M',
        ),
        isFalse,
      );
      expect(
        isSupportedThirtyDayTrialPricing(
          phaseCount: 2,
          firstPriceAmountMicros: 0,
          firstBillingPeriod: 'P30D',
          recurringPriceAmountMicros: 0,
          recurringBillingPeriod: 'P1M',
        ),
        isFalse,
      );
    });

    test('accepts only a single-phase paid monthly base plan', () {
      expect(
        isSupportedRegularMonthlyPricing(
          phaseCount: 1,
          priceAmountMicros: 680000000,
          billingPeriod: 'P1M',
        ),
        isTrue,
      );
      expect(
        isSupportedRegularMonthlyPricing(
          phaseCount: 2,
          priceAmountMicros: 680000000,
          billingPeriod: 'P1M',
        ),
        isFalse,
      );
    });
  });

  group('obfuscatedAccountIdForUser', () {
    test('uses a stable SHA-256 identifier without exposing the account id', () {
      expect(
        obfuscatedAccountIdForUser('00000000-0000-0000-0000-000000000000'),
        '12b9377cbe7e5c94e8a70d9d23929523d14afa954793130f8a3959c7b849aca8',
      );
    });
  });

  group('buildReportInsertPayload', () {
    test('uses the required anonymous label and omits optional identifying fields', () {
      final payload = buildReportInsertPayload(
        phoneNumber: '09012345678',
        category: '営業電話',
        description: '繰り返し営業電話があった',
      );
      expect(payload['name'], '匿名ユーザー');
      expect(payload['phone_number'], '09012345678');
      expect(payload['category'], '営業電話');
      expect(payload['description'], '繰り返し営業電話があった');
      expect(payload['status'], 'pending');
      expect(payload['user_id'], isNull);
      expect(payload.containsKey('company_name'), isFalse);
      expect(payload.containsKey('reporter_name'), isFalse);
    });

    test('associates authenticated reports with the signed-in user', () {
      final payload = buildReportInsertPayload(
        phoneNumber: '09012345678',
        category: '営業電話',
        description: '',
        userId: 'user-123',
      );
      expect(payload['name'], '匿名ユーザー');
      expect(payload['description'], isNull);
      expect(payload['user_id'], 'user-123');
    });
  });

  group('normalizePhone', () {
    test('removes spaces, hyphens and plus signs', () {
      expect(normalizePhone('+81 90-1234-5678'), '09012345678');
      expect(normalizePhone('+81 (0)90-1234-5678'), '09012345678');
      expect(normalizePhone('0081 3-1234-5678'), '0312345678');
    });

    test('keeps digits only', () {
      expect(normalizePhone('(03) 1234-5678'), '0312345678');
    });

    test('normalizes international Japanese numbers with and without plus', () {
      expect(normalizePhone('81 90-1234-5678'), '09012345678');
      expect(normalizePhone('0081 (0)90-1234-5678'), '09012345678');
      expect(normalizePhone('+81 3-1234-5678'), '0312345678');
    });

    test('does not alter ordinary domestic numbers', () {
      expect(normalizePhone('090-1234-5678'), '09012345678');
      expect(normalizePhone('03-1234-5678'), '0312345678');
    });

    test('does not rewrite non-Japanese international prefixes', () {
      expect(normalizePhone('+1 202-555-0100'), '12025550100');
      expect(normalizePhone('+44 20 7946 0958'), '442079460958');
    });

    test('handles Japanese country prefix with punctuation and full-width separators', () {
      expect(normalizePhone('+81（0）90－1234－5678'), '09012345678');
      expect(normalizePhone('0081-3-1234-5678'), '0312345678');
    });

    test('normalizes full-width Japanese digits', () {
      expect(normalizePhone('０９０－１２３４－５６７８'), '09012345678');
      expect(normalizePhone('＋８１ ９０－１２３４－５６７８'), '09012345678');
      expect(normalizePhone('＋８１ ３－１２３４－５６７８'), '0312345678');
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

    test('keeps search variants unique and ordered for domestic numbers', () {
      final variants = phoneSearchVariants('0312345678');
      expect(variants.toSet().length, variants.length);
      expect(variants.first, '0312345678');
      expect(variants, contains('81312345678'));
      expect(variants, contains('0081312345678'));
    });
  });

  group('reportSubmissionError', () {
    test('explains authenticated user rate limit', () {
      expect(
        reportSubmissionError('report_rate_limit_user'),
        '報告は1時間に5件までです。時間をおいて再度お試しください。',
      );
    });

    test('explains anonymous phone rate limit', () {
      expect(
        reportSubmissionError('report_rate_limit_anonymous_phone'),
        '同じ電話番号への匿名報告は1時間に3件までです。時間をおいて再度お試しください。',
      );
    });

    test('explains user identity mismatch safely', () {
      expect(
        reportSubmissionError('report_user_mismatch'),
        'ログイン状態を確認して、もう一度お試しください。',
      );
    });

    test('does not expose unknown server errors', () {
      expect(
        reportSubmissionError('internal database details'),
        '送信できませんでした。入力内容と通信状況を確認してください。',
      );
    });
  });

  group('isValidEmailAddress', () {
    test('accepts a normal email address', () {
      expect(isValidEmailAddress('person@example.com'), isTrue);
      expect(isValidEmailAddress('  person.name+tag@example.co.jp  '), isTrue);
    });

    test('rejects empty, incomplete and whitespace-containing addresses', () {
      expect(isValidEmailAddress(''), isFalse);
      expect(isValidEmailAddress('person'), isFalse);
      expect(isValidEmailAddress('person@'), isFalse);
      expect(isValidEmailAddress('person@example'), isFalse);
      expect(isValidEmailAddress('person @example.com'), isFalse);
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
