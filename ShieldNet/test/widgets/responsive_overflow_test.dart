import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shieldnet/core/providers/app_providers.dart';
import 'package:shieldnet/core/services/auth_service.dart';
import 'package:shieldnet/core/widgets/floating_glass_dock.dart';
import 'package:shieldnet/features/call_filtering/presentation/pages/activity_page.dart';
import 'package:shieldnet/features/call_filtering/presentation/pages/dashboard_page.dart';
import 'package:shieldnet/features/call_filtering/presentation/widgets/metrics_strip.dart';
import 'package:shieldnet/features/call_filtering/presentation/widgets/monthly_serenity_report_card.dart';
import 'package:shieldnet/features/settings/presentation/pages/preferences_page.dart';
import 'package:shieldnet/features/settings/presentation/pages/settings_page.dart';
import 'package:shieldnet/features/settings/presentation/widgets/auth_bottom_sheet.dart';
import 'package:shieldnet/features/settings/presentation/widgets/admin_overview_tab.dart';
import 'package:shieldnet/l10n/app_localizations.dart';

class FakeResponsiveAuthNotifier extends StateNotifier<UserModel?> implements AuthNotifier {
  FakeResponsiveAuthNotifier(super.initialState);

  @override
  Future<void> checkCurrentUser() async {}

  @override
  Future<void> validateSession() async {}

  @override
  Future<void> logout() async {
    state = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Zero-Overflow Standard — Tests Multi-Résolutions & Accessibilité Texte', () {
    final viewports = [
      {'name': 'Compact Mobile (360x640)', 'size': const Size(360, 640)},
      {'name': 'iPhone SE (375x667)', 'size': const Size(375, 667)},
      {'name': 'Modern Phone (390x844)', 'size': const Size(390, 844)},
    ];

    final textScalers = [
      {'label': '1.0x (Standard)', 'scaler': TextScaler.noScaling},
      {'label': '1.22x (Mode Aînés / Senior)', 'scaler': const TextScaler.linear(1.22)},
      {'label': '1.40x (Grande Accessibilité)', 'scaler': const TextScaler.linear(1.40)},
    ];

    for (final vp in viewports) {
      final vpSize = vp['size'] as Size;
      final vpName = vp['name'] as String;

      for (final ts in textScalers) {
        final scaler = ts['scaler'] as TextScaler;
        final tsLabel = ts['label'] as String;

        testWidgets('MetricsStrip & SerenityReport sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: Scaffold(
                    body: ListView(
                      children: const [
                        MetricsStrip(
                          interceptedCount: 42,
                          totalProtected: 1560,
                        ),
                        SizedBox(height: 16),
                        MonthlySerenityReportCard(
                          totalBlockedCalls: 28,
                          totalBlockedSms: 7,
                          neighborSpoofBlocked: 12,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.binding.takeException(), isNull, reason: 'Aucun overflow RenderFlex toléré sur $vpName ($tsLabel)');
        });

        testWidgets('FloatingGlassDock sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: vpSize,
                  textScaler: scaler,
                ),
                child: Scaffold(
                  bottomNavigationBar: FloatingGlassDock(
                    selectedIndex: 0,
                    onIndexChanged: (_) {},
                    items: const [
                      DockItem(
                        icon: Icons.shield_outlined,
                        selectedIcon: Icons.shield_rounded,
                        label: 'Bouclier',
                      ),
                      DockItem(
                        icon: Icons.history_rounded,
                        selectedIcon: Icons.history_rounded,
                        label: 'Activité',
                      ),
                      DockItem(
                        icon: Icons.tune_rounded,
                        selectedIcon: Icons.tune_rounded,
                        label: 'Réglages',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.binding.takeException(), isNull, reason: 'FloatingGlassDock ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('SettingsPage sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(null)),
              ],
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: const SettingsPage(),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.binding.takeException(), isNull, reason: 'SettingsPage ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('AuthBottomSheet sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(null)),
              ],
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: const Scaffold(
                    body: AuthBottomSheet(),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.binding.takeException(), isNull, reason: 'AuthBottomSheet ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('AdminOverviewTab sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final statsSample = {
            'active_users': 120,
            'total_blocked': 850,
            'filtered_calls_count': 342,
            'false_positives_prevented': 18,
            'total_reports': 54,
            'total_whitelisted': 12,
            'users_by_country': {'CA': 95, 'US': 25},
            'users_by_province': [
              {'province_or_state': 'QC', 'country': 'CA', 'total': 82},
              {'province_or_state': 'ON', 'country': 'CA', 'total': 13},
            ],
          };

          final syncStatusSample = {
            'total_version': 4,
            'total_active': 850,
          };

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(
                  UserModel(
                    id: 1,
                    email: 'admin@shieldnet.app',
                    name: 'SOC Admin',
                    role: 'ADMIN',
                    isStaff: true,
                    isSuperuser: true,
                  ),
                )),
              ],
              child: MaterialApp(
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: Scaffold(
                    body: AdminOverviewTab(
                      stats: statsSample,
                      syncStatus: syncStatusSample,
                      isLoadingStats: false,
                      isSyncingClient: false,
                      onPurge: () {},
                      onConsensusAudit: () {},
                      onDeltaSync: () {},
                      onFullSync: () {},
                      onRefresh: () {},
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.pumpAndSettle();
          expect(tester.binding.takeException(), isNull, reason: 'AdminOverviewTab ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('DashboardPage sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final isSenior = tsLabel.contains('Aînés');
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(null)),
                seniorModeProvider.overrideWithValue(isSenior),
              ],
              child: MaterialApp(
                locale: const Locale('fr'),
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: const [Locale('fr'), Locale('en')],
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: const DashboardPage(),
                ),
              ),
            ),
          );

          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.binding.takeException(), isNull, reason: 'DashboardPage ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('PreferencesPage sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final isSenior = tsLabel.contains('Aînés');
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(null)),
                seniorModeProvider.overrideWithValue(isSenior),
              ],
              child: MaterialApp(
                locale: const Locale('fr'),
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: const [Locale('fr'), Locale('en')],
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: const PreferencesPage(),
                ),
              ),
            ),
          );

          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.binding.takeException(), isNull, reason: 'PreferencesPage ne doit pas déborder sur $vpName ($tsLabel)');
        });

        testWidgets('ActivityPage sans overflow sur $vpName avec texte $tsLabel', (tester) async {
          tester.view.physicalSize = Size(vpSize.width * 2, vpSize.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          final isSenior = tsLabel.contains('Aînés');
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authNotifierProvider.overrideWith((ref) => FakeResponsiveAuthNotifier(null)),
                seniorModeProvider.overrideWithValue(isSenior),
              ],
              child: MaterialApp(
                locale: const Locale('fr'),
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: const [Locale('fr'), Locale('en')],
                home: MediaQuery(
                  data: MediaQueryData(
                    size: vpSize,
                    textScaler: scaler,
                  ),
                  child: const ActivityPage(),
                ),
              ),
            ),
          );

          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.binding.takeException(), isNull, reason: 'ActivityPage ne doit pas déborder sur $vpName ($tsLabel)');
        });
      }
    }
  });
}
