import 'dart:io';

import 'package:ayg/constants/app_strings.dart';
import 'package:ayg/content/daily_calorie_target_explanation.dart';
import 'package:flutter_test/flutter_test.dart';

/// 公開ページだけが移転先へ転送する。アプリ内の legal/ には転送を置かない。
/// 本文は同じで、docs/legal にだけ canonical と meta refresh がある。
String legalBodyWithoutPublicRedirect(String html) {
  return html
      .replaceAll(
        RegExp(
          r'\n    <link rel="canonical" href="https://ayg\.life/calonavi/legal/[^"]+" />',
        ),
        '',
      )
      .replaceAll(
        RegExp(
          r'\n    <meta http-equiv="refresh" content="0; url=https://ayg\.life/calonavi/legal/[^"]+" />',
        ),
        '',
      );
}

void expectPublicLegalMatchesAppCopy(String appPath, String publicPath) {
  final app = File(appPath).readAsStringSync();
  final published = File(publicPath).readAsStringSync();
  expect(app, isNot(contains('http-equiv="refresh"')), reason: appPath);
  expect(app, isNot(contains('rel="canonical"')), reason: appPath);
  expect(
    published,
    contains('https://ayg.life/calonavi/legal/'),
    reason: publicPath,
  );
  expect(legalBodyWithoutPublicRedirect(published), app, reason: publicPath);
}

void main() {
  test('iOS copy does not name another store or OS', () {
    final explanation = DailyCalorieTargetExplanation.sections
        .map((section) => '${section.$1}\n${section.$2}')
        .join('\n');
    expect(explanation, isNot(contains('Android')));
    expect(explanation, isNot(contains('Google Play')));
    expect(explanation, isNot(contains('Health Connect')));
    expect(explanation, contains('ヘルスケア'));

    for (final path in [
      'legal/terms.html',
      'legal/tokushoho.html',
      'docs/legal/terms.html',
      'docs/legal/tokushoho.html',
    ]) {
      final html = File(path).readAsStringSync();
      expect(html, isNot(contains('Google Play')), reason: path);
      expect(html, isNot(contains('Android')), reason: path);
      expect(html, contains('App Store'), reason: path);
    }
  });

  test('Sign in with Apple and Health purpose strings are in the iOS target', () {
    final entitlements = File(
      'ios/Runner/Runner.entitlements',
    ).readAsStringSync();
    expect(entitlements, contains('com.apple.developer.applesignin'));
    expect(entitlements, contains('Default'));

    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('NSHealthShareUsageDescription'));
    expect(plist, contains('<key>NSHealthUpdateUsageDescription</key>'));
    expect(
      plist,
      contains(
        'カロナビはヘルスケアへデータを書き込みません。読み取りに使うヘルスケア連携ライブラリが更新の許可説明を必要とするため、この説明を表示しています。アプリが行うのは、生年月日、性別、身長、体重、アクティブエネルギー、ワークアウトの読み取りだけです。',
      ),
    );
    expect(plist, contains('生年月日、性別、身長、体重、アクティブエネルギー、ワークアウト'));
    expect(plist, isNot(contains('ヘルスケアへ書き込みません')));
    expect(plist, isNot(contains('必要に応じてHealthデータを更新')));
  });

  test('published plus prices are the tax-included catalog', () {
    const sentence =
        '月額980円、半年4,900円（月あたり約817円。1か月分お得）、年額8,800円（月あたり約733円。月額より約25%お得）';
    for (final path in [
      'legal/terms.html',
      'docs/legal/terms.html',
      'legal/tokushoho.html',
      'docs/legal/tokushoho.html',
      'docs/app-store-listing-ja.md',
      'docs/index.html',
    ]) {
      expect(File(path).readAsStringSync(), contains(sentence), reason: path);
    }
    expectPublicLegalMatchesAppCopy(
      'legal/terms.html',
      'docs/legal/terms.html',
    );
    expectPublicLegalMatchesAppCopy(
      'legal/tokushoho.html',
      'docs/legal/tokushoho.html',
    );
    expect(AppStrings.plusFallbackMonthlyPrice, '¥980');
    expect(AppStrings.plusFallbackHalfYearPrice, '¥4,900');
    expect(AppStrings.plusFallbackYearlyPrice, '¥8,800');
    expect(980 * 5, 4900);
    expect((4900 / 6).round(), 817);
    expect((8800 / 12).round(), 733);
    final yearlyPerMonth = 8800 / 12;
    expect((980 - yearlyPerMonth) / 980, closeTo(0.2517, 0.0001));
  });

  test('privacy policy names Singapore and drops draft wording', () {
    const required = [
      '3-2. 利用状況の記録',
      '保存先はシンガポールです（Supabase, Inc. のデータベース。Amazon Web Services のシンガポール地域）。シンガポールには個人情報保護法（PDPA）があり、運営者はその制度を把握したうえで保存します。',
      'Apple Health（Apple Inc.）の連携を許諾した場合の、',
      'Apple Health との連携は任意です。使わない場合は、活動量の手選択で目標を計算します。許諾の取り消しは、iPhone の設定（ヘルスケア）から行えます。',
      'Apple Health から取得したデータは、',
      'Google LLC（Google ログイン）',
      'Supabase, Inc.（クラウド上のデータベースと認証。保存先はシンガポール）',
      '個人データは日本国外（Supabase はシンガポール）で取り扱われます。',
      'アカウントを削除すると、氏名、メールアドレス、ログイン情報、生年月日、メモ、購入の取引番号との対応は消します。食事・運動・体重などの記録と操作の記録は、利用者IDとは別の番号を付け、サービスの改善のために残します。残すのは、性別、身長、体重、目標の種類、年代の幅、アカウントを作った月、プラン、集計から外すかどうか、削除した時刻（時まで）、食事の名前と量とカロリーとPFCと食品マスタの版、運動の名前と時間と消費カロリー、体重とその記録元、お酒の名前と量と単位と度数と総カロリーと純アルコール量とアルコール由来カロリー、ワークアウトの種目と消費カロリー、食品の検索語とその記録元、テンプレートを使った回数、コーチの提案を登録したかどうか、有料機能の操作（機能名と商品ID）、画面の操作、アプリの操作（発生元、系統、アプリの版）です。時刻は時までです。運動の検索語、テンプレートの名前と中身、メモの文面は残しません。運動の検索の記録元は残します。',
      'アカウントを削除すると、氏名、メールアドレス、ログイン情報、生年月日、メモ、購入の取引番号との対応は消します。食事・運動・体重などの記録と操作の記録は、利用者IDとは別の番号を付け、性別、身長、体重、食事の名前、食品の検索語などを含めて、サービスの改善のために残します。',
    ];
    expectPublicLegalMatchesAppCopy(
      'legal/privacy.html',
      'docs/legal/privacy.html',
    );
    for (final path in ['legal/privacy.html', 'docs/legal/privacy.html']) {
      final html = File(path).readAsStringSync();
      for (final phrase in required) {
        expect(html, contains(phrase), reason: path);
      }
      expect(html, isNot(contains('社長確認')), reason: path);
      expect(html, isNot(contains('文案')), reason: path);
      expect(html, isNot(contains('Health Connect')), reason: path);
      expect(html, isNot(contains('最終更新日は 2026-10-07 です。')), reason: path);
      expect(html, isNot(contains('期限が来たら捨てます')), reason: path);
      expect(html, contains('アプリの機能にだけ使い'), reason: path);
      expect(html, isNot(contains('アプリの機能と分析にだけ')), reason: path);
      expect(html, isNot(contains('本人を特定できない')), reason: path);
      expect(html, isNot(contains('年代・性別など大まかな属性のみ')), reason: path);
      expect(html, contains('推定に使った正規化した食品名と量は残します'), reason: path);
      expect(
        html,
        contains('委託先（Anthropic, PBC を含む）は、このポリシーと同等以上の保護をします。'),
        reason: path,
      );
      expect(html, contains('外食・コンビニ'), reason: path);
      expect(html, contains('設定の「AIへの送信」がオフのときは送りません'), reason: path);
    }
    const kept =
        '集計から外すかどうか、削除した時刻（時まで）、食事の名前と量とカロリーとPFCと食品マスタの版、運動の名前と時間と消費カロリー、体重とその記録元、お酒の名前と量と単位と度数と総カロリーと純アルコール量とアルコール由来カロリー';
    const appEvents = '画面の操作、アプリの操作（発生元、系統、アプリの版）';
    for (final path in [
      'legal/terms.html',
      'docs/legal/terms.html',
      'legal/account-deletion.html',
      'docs/legal/account-deletion.html',
      'lib/constants/app_strings.dart',
    ]) {
      final text = File(path).readAsStringSync();
      expect(text, contains(kept), reason: path);
      expect(text, contains(appEvents), reason: path);
      expect(text, contains('運動の検索の記録元は残します'), reason: path);
      expect(text, isNot(contains('画面とアプリの操作')), reason: path);
    }
    expectPublicLegalMatchesAppCopy(
      'legal/account-deletion.html',
      'docs/legal/account-deletion.html',
    );
    expect(
      AppStrings.accountDeletionConfirmBody,
      contains('${AppStrings.accountDeletionRemovesBody}は消します。'),
    );
    expect(AppStrings.accountDeletionConfirmBody, contains(appEvents));
    expect(
      File('legal/terms.html').readAsStringSync(),
      contains('同じ Apple ID では1回です'),
    );
    expect(
      File('legal/terms.html').readAsStringSync(),
      contains('無料期間中に購入した場合、無料期間の残りは失効します。'),
    );
    expect(
      File('legal/tokushoho.html').readAsStringSync(),
      contains('各購入画面の表示が正です'),
    );
    for (final path in [
      'docs/app-store-listing-ja.md',
      'lib/constants/app_strings.dart',
      'lib/screens/food/chain_food_lookup_screen.dart',
      'legal/terms.html',
      'legal/privacy.html',
    ]) {
      expect(
        File(path).readAsStringSync(),
        isNot(contains('セブン')),
        reason: path,
      );
    }
    expect(
      File('lib/services/daily_coach.dart').readAsStringSync(),
      isNot(contains('歩数')),
    );
    expect(
      File(
        'lib/screens/settings/settings_health_activity_screen.dart',
      ).readAsStringSync(),
      isNot(contains('連携する（推奨）')),
    );
  });

  test('estimate caches stay for reuse and are not described as discarded', () {
    const banned = '期限が来たら捨てます';
    const searchKept =
        '同じ検索の推定は、同じ利用者が再利用するために残します。キャッシュは食品の一覧としては出さず、他の利用者には出しません。アカウントを削除すると消します';
    const cookKept =
        '手持ちの食材だけでは作れる案が無かったときだけ、正規化した食材名と時刻を残します。利用者の識別子は入れないので、アカウントを削除しても消えません';
    for (final path in [
      'legal/privacy.html',
      'docs/legal/privacy.html',
      'legal/terms.html',
      'docs/legal/terms.html',
      'docs/app-store-privacy.md',
      'lib/screens/settings/analytics_settings_screen.dart',
      'supabase/functions/README.md',
    ]) {
      final text = File(path).readAsStringSync();
      expect(text, isNot(contains(banned)), reason: path);
      expect(text, isNot(contains('期限を過ぎた行は、次にその機能を使ったときに消します')), reason: path);
    }
    for (final path in ['legal/privacy.html', 'docs/legal/privacy.html']) {
      final html = File(path).readAsStringSync();
      expect(html, contains(searchKept), reason: path);
      expect(html, contains(cookKept), reason: path);
      expect(html, contains('推定に使ったあと捨てます'), reason: path);
    }
    final terms = File('legal/terms.html').readAsStringSync();
    expect(terms, contains('入力した食材や条件は外部のAI事業者へ送りません'));
    expect(terms, contains(cookKept));
    expect(terms, isNot(contains('献立の推定のため Anthropic')));
    final screen = File(
      'lib/screens/settings/analytics_settings_screen.dart',
    ).readAsStringSync();
    expect(screen, contains('推定は同じ利用者が再利用するために残し、アカウントを削除すると消します'));
    expect(screen, isNot(contains('自炊コーチの、手元にある食材')));
    expect(
      File('supabase/functions/_shared/expired_cache.ts').existsSync(),
      isFalse,
    );
    expect(
      File('supabase/functions/expired_cache_test.ts').existsSync(),
      isFalse,
    );
    for (final path in [
      'supabase/functions/lookup-food-text/handler.ts',
      'supabase/functions/cook-coach/handler.ts',
    ]) {
      expect(
        File(path).readAsStringSync(),
        isNot(contains('deleteExpiredCache')),
      );
    }
  });
}
