import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:tripline/api/account_repository.dart';
import 'package:tripline/api/providers.dart';
import 'package:tripline/features/account/access_tokens_screen.dart';
import 'package:tripline/features/account/third_party_access_widgets.dart';
import 'package:tripline/features/bot/bot_screen.dart';
import 'package:tripline/features/trips/trips_list_screen.dart';
import 'package:tripline/models/trip.dart';
import 'package:tripline/models/user.dart';
import 'package:tripline/theme/app_theme.dart';

class _MockAccountRepository extends Mock implements AccountRepository {}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this._user);

  final UserInfo? _user;

  @override
  Future<UserInfo?> build() async => _user;
}

const _user = UserInfo(id: 'u1', email: 'ray@example.com', emailVerified: true);

void main() {
  Future<GoRouter> pumpBot(WidgetTester tester, {UserInfo? user}) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final router = GoRouter(
      initialLocation: '/bot',
      routes: [
        GoRoute(path: '/bot', builder: (_, _) => const BotScreen()),
        GoRoute(
          path: '/welcome',
          builder: (_, state) => Text('welcome ${state.uri}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(user)),
          accountRepositoryProvider.overrideWithValue(_MockAccountRepository()),
          myTripsProvider.overrideWith(
            (ref) => Stream.value(const <TripSummary>[]),
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('已登入：說明卡有建立存取權杖與用 Claude 連接，下方是接入說明', (tester) async {
    await pumpBot(tester, user: _user);

    expect(find.text('讓你的 Bot 管理行程'), findsOneWidget);
    expect(
      find.text(
        'Tripline 不內建 AI。把 MuseBot、Claude 這類 Bot 接上公開 MCP，'
        '它就能以你的身分查看與編輯行程、做健檢、整理筆記，改動立即生效。',
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('bot-create-access-token')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('bot-connect-claude')), findsOneWidget);
    expect(find.byKey(const ValueKey('bot-login')), findsNothing);
    final url = tester.widget<SelectableText>(
      find.byKey(const ValueKey('bot-guide-mcp-url')),
    );
    expect(url.data, kPublicMcpUrl);
  });

  testWidgets('建立存取權杖開啟建立表單', (tester) async {
    await pumpBot(tester, user: _user);

    await tester.tap(find.byKey(const ValueKey('bot-create-access-token')));
    await tester.pumpAndSettle();

    expect(find.byType(AccessTokenCreateScreen), findsOneWidget);
  });

  testWidgets('用 Claude 連接捲到 Claude 連接器段落', (tester) async {
    await pumpBot(tester, user: _user);
    final section = find.byKey(const ValueKey('bot-guide-claude'));
    final before = tester.getTopLeft(section).dy;
    expect(before, greaterThan(844));

    await tester.tap(find.byKey(const ValueKey('bot-connect-claude')));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(section).dy, lessThan(844 / 2));
  });

  testWidgets('MuseBot 範例是可貼進 mcp.json 的設定', (tester) async {
    await pumpBot(tester, user: _user);

    final json = tester
        .widget<SelectableText>(
          find.byKey(const ValueKey('bot-guide-musebot-json')),
        )
        .data!;
    expect(
      json,
      '{\n'
      '  "mcpServers": {\n'
      '    "tripline": {\n'
      '      "url": "$kPublicMcpUrl",\n'
      '      "headers": {\n'
      '        "Authorization": "Bearer <你的存取權杖>"\n'
      '      }\n'
      '    }\n'
      '  }\n'
      '}',
    );
  });

  testWidgets('複製鈕把網址放進剪貼簿', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpBot(tester, user: _user);

    await tester.tap(find.byTooltip('複製').first);
    await tester.pump();

    expect(copied, kPublicMcpUrl);
  });

  testWidgets('未登入：只有說明與登入，登入後回到 Bot 頁', (tester) async {
    final router = await pumpBot(tester);

    expect(find.text('讓你的 Bot 管理行程'), findsOneWidget);
    expect(find.byKey(const ValueKey('bot-create-access-token')), findsNothing);
    expect(find.byKey(const ValueKey('bot-connect-claude')), findsNothing);
    expect(find.byKey(const ValueKey('bot-open-connected-apps')), findsNothing);
    expect(find.byKey(const ValueKey('account-avatar-button')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('bot-login')));
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/welcome?redirect_after=%2Fbot',
    );
  });
}
