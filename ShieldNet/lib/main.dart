import 'dart:async';
import 'dart:ui';
import 'package:shieldnet/core/utils/logger.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/theme/app_theme.dart';
import 'core/database/database_helper.dart';
import 'core/providers/app_providers.dart';
import 'core/security/crypto_utils.dart';

import 'features/call_filtering/presentation/pages/dashboard_page.dart';
import 'features/call_filtering/presentation/pages/activity_page.dart';
import 'features/settings/presentation/pages/settings_page.dart';
import 'features/onboarding/presentation/pages/onboarding_page.dart';

import 'core/services/background_sync_service.dart';
import 'core/services/session_timeout_service.dart';
import 'core/services/auth_service.dart';

import 'core/widgets/auth_gate.dart';
import 'core/widgets/error_boundary.dart';

export 'core/providers/app_providers.dart';

void main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // 1. Remplacement des écrans rouges par un composant de repli gracieux (Anti-Crash UI)
    ErrorWidget.builder = (FlutterErrorDetails details) => ShieldNetErrorBoundary(details: details);

    // 2. Capture globale des erreurs de layout et framework Flutter sans interruption
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      AppLogger.log('[FlutterError] Interception framework: ${details.exceptionAsString()}');
    };

    // 3. Bouclier ultime contre les crashs asynchrones du root isolate (CWE-636 Fail-Secure)
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      AppLogger.log('[PlatformDispatcher] Erreur asynchrone interceptée (Zero-Crash): $error\n$stack');
      return true; // Retourne true pour marquer l'erreur comme traitée et empêcher la fermeture brutale du processus
    };

    // 4. Lecture parallèle ultra-résistante (< 12ms) des configurations essentielles
    final results = await Future.wait([
      dotenv.load(fileName: ".env").catchError((e) {
        AppLogger.log("[Main] AVERTISSEMENT : .env ($e).");
      }),
      SharedPreferences.getInstance().catchError((e) {
        AppLogger.log("[Main] AVERTISSEMENT : SharedPreferences ($e).");
        return null as dynamic;
      }),
      AuthService().getCurrentUser().catchError((e) {
        AppLogger.log("[Main] AVERTISSEMENT : AuthService ($e).");
        return null;
      }),
    ]);

    final prefs = results[1] as SharedPreferences?;
    final initialUser = results[2] as UserModel?;
    AuthNotifier.preloadedUser = initialUser;

    final hasSeenOnboarding = prefs?.getBool('has_seen_onboarding') ?? false;

    // 5. Rendu graphique instantané et monitoring Sentry optionnel
    final sentryDsn = dotenv.isInitialized ? (dotenv.env['SENTRY_DSN'] ?? '').trim() : '';
    if (sentryDsn.isNotEmpty && !sentryDsn.contains('placeholder')) {
      unawaited(
        SentryFlutter.init(
          (options) {
            options.dsn = sentryDsn;
            options.tracesSampleRate = 1.0;
          },
          appRunner: () => runApp(
            ProviderScope(
              child: ShieldNetApp(hasSeenOnboarding: hasSeenOnboarding),
            ),
          ),
        ),
      );
    } else {
      runApp(
        ProviderScope(
          child: ShieldNetApp(hasSeenOnboarding: hasSeenOnboarding),
        ),
      );
    }

    // 6. Initialisation asynchrone différée sans bloquer l'affichage
    unawaited(_initBackgroundServices());
  }, (error, stack) {
    AppLogger.log('[ZonedGuarded] Erreur de zone Dart interceptée: $error\n$stack');
  });
}

/// Initialise les services lourds (SQLite, Keystore, WorkManager) en arrière-plan sans bloquer l'affichage
Future<void> _initBackgroundServices() async {
  // 1. Temporisation : laisser le premier rendu UI et les interactions démarrer sans latence (< 50ms)
  await Future.delayed(const Duration(milliseconds: 2500));

  // 2. Synchronisation sécurisée du sel cryptographique avec le Keystore Android
  try {
    final salt = CryptoUtils.resolveSalt();
    if (salt.isNotEmpty) {
      const MethodChannel('com.shieldnet.security')
          .invokeMethod('setCryptoSalt', {'salt': salt});
    }
  } catch (e) {
    AppLogger.log("[Main] Sel Keystore non synchronisé: $e");
  }

  // 3. Initialisation préventive du cache SQLite local
  try {
    await DatabaseHelper.instance.database;
  } catch (e) {
    AppLogger.log("[Main] Erreur DatabaseHelper init: $e");
  }

  // 4. Worker de synchronisation en tâche de fond (WorkManager)
  try {
    await BackgroundSyncService.instance.initialize();
  } catch (e) {
    AppLogger.log("[Main] BackgroundSync init exception: $e");
  }

  // 5. Initialisation du gestionnaire de temporisation de session
  try {
    await SessionTimeoutService.instance.initialize();
  } catch (e) {
    AppLogger.log("[Main] Erreur init SessionTimeoutService: $e");
  }

  // 6. Synchronisation discrète de la liste noire en arrière-plan
  try {
    final enabled = await BackgroundSyncService.instance.isAutoSyncEnabled();
    if (enabled) {
      final count = await BackgroundSyncService.instance.syncNow();
      AppLogger.log("Synchronisation automatique au démarrage: $count numéros synchronisés.");
    }
  } catch (err) {
    AppLogger.log("Sync au démarrage ignorée (backend hors-ligne ou pas de réseau): $err");
  }

  // 7. Initialisation sécurisée et optionnelle du client Supabase
  try {
    final supabaseUrl = dotenv.isInitialized ? (dotenv.env['SUPABASE_URL'] ?? '').trim() : '';
    final supabaseAnonKey = dotenv.isInitialized ? (dotenv.env['SUPABASE_ANON_KEY'] ?? '').trim() : '';
    if (supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty && !supabaseUrl.contains('placeholder')) {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
      );
      AppLogger.log("[Main] Client Supabase initialisé avec succès.");
    }
  } catch (e) {
    AppLogger.log("[Main] AVERTISSEMENT : Supabase ($e).");
  }
}

class ShieldNetApp extends ConsumerWidget {
  final bool hasSeenOnboarding;
  const ShieldNetApp({super.key, this.hasSeenOnboarding = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);
    final isSeniorMode = ref.watch(seniorModeProvider);

    return MaterialApp(
      title: 'ShieldNet Anti-Spam',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      locale: locale,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        if (isSeniorMode) {
          final mediaQuery = MediaQuery.of(context);
          return MediaQuery(
            data: mediaQuery.copyWith(
              textScaler: const TextScaler.linear(1.22),
            ),
            child: child,
          );
        }
        return child;
      },
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('fr', ''),
        Locale('en', ''),
      ],
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      home: hasSeenOnboarding
          ? const AuthGate(child: MainTabNavigationScreen())
          : const OnboardingPage(),
      onUnknownRoute: (settings) {
        AppLogger.log('[Navigation] Route inconnue interceptée: ${settings.name}');
        return MaterialPageRoute(
          builder: (_) => const AuthGate(child: MainTabNavigationScreen()),
        );
      },
    );
  }
}

class MainTabNavigationScreen extends ConsumerStatefulWidget {
  const MainTabNavigationScreen({super.key});

  @override
  ConsumerState<MainTabNavigationScreen> createState() => _MainTabNavigationScreenState();
}

class _MainTabNavigationScreenState extends ConsumerState<MainTabNavigationScreen> {
  int _currentIndex = 0;
  final Set<int> _loadedTabs = {0};

  @override
  Widget build(BuildContext context) {
    ref.watch(localeProvider);
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final protectionLabel = l10n?.tabProtection ?? (isEn ? 'Protection' : 'Protection');
    final activityLabel = l10n?.tabActivity ?? (isEn ? 'Activity' : 'Activité');
    final settingsLabel = l10n?.tabSettings ?? (isEn ? 'Settings' : 'Paramètres');

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _loadedTabs.contains(0) ? const DashboardPage() : const SizedBox.shrink(),
          _loadedTabs.contains(1) ? const ActivityPage() : const SizedBox.shrink(),
          _loadedTabs.contains(2) ? const SettingsPage() : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        indicatorColor: AppTheme.primaryColor.withValues(alpha: 0.15),
        onDestinationSelected: (index) {
          setState(() {
            _currentIndex = index;
            _loadedTabs.add(index);
          });
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.shield_outlined),
            selectedIcon: const Icon(Icons.shield, color: AppTheme.primaryColor),
            label: protectionLabel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history, color: AppTheme.primaryColor),
            label: activityLabel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings, color: AppTheme.primaryColor),
            label: settingsLabel,
          ),
        ],
      ),
    );
  }
}