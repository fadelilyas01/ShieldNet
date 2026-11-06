import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/section_header.dart';
import '../../../../l10n/app_localizations.dart';

/// Page dédiée regroupant les préférences d'affichage, d'accessibilité et de langue
class PreferencesPage extends ConsumerWidget {
  const PreferencesPage({super.key});

  String _getThemeLabel(ThemeMode mode, AppLocalizations? l10n, bool isEn) {
    switch (mode) {
      case ThemeMode.system:
        return l10n?.themeSystem ?? (isEn ? 'System' : 'Système');
      case ThemeMode.light:
        return l10n?.themeLight ?? (isEn ? 'Light' : 'Clair');
      case ThemeMode.dark:
        return l10n?.themeDark ?? (isEn ? 'Dark' : 'Sombre');
    }
  }

  void _showThemePicker(BuildContext context, WidgetRef ref, ThemeMode currentMode, bool isEn, AppLocalizations? l10n, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: AppTheme.cardBg(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(color: AppTheme.borderColor(isDark)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 12),
                child: Text(
                  isEn ? 'Select Theme' : 'Choisir le thème',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
              _buildPickerTile(
                label: l10n?.themeSystem ?? (isEn ? 'System (Automatic)' : 'Système (Automatique)'),
                isSelected: currentMode == ThemeMode.system,
                isDark: isDark,
                onTap: () {
                  ref.read(themeModeProvider.notifier).setThemeMode(ThemeMode.system);
                  Navigator.pop(ctx);
                },
              ),
              _buildPickerTile(
                label: l10n?.themeLight ?? (isEn ? 'Light Mode' : 'Mode Clair'),
                isSelected: currentMode == ThemeMode.light,
                isDark: isDark,
                onTap: () {
                  ref.read(themeModeProvider.notifier).setThemeMode(ThemeMode.light);
                  Navigator.pop(ctx);
                },
              ),
              _buildPickerTile(
                label: l10n?.themeDark ?? (isEn ? 'Dark Mode' : 'Mode Sombre'),
                isSelected: currentMode == ThemeMode.dark,
                isDark: isDark,
                onTap: () {
                  ref.read(themeModeProvider.notifier).setThemeMode(ThemeMode.dark);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLanguagePicker(BuildContext context, WidgetRef ref, String currentLang, bool isEn, bool isDark) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: AppTheme.cardBg(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(color: AppTheme.borderColor(isDark)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 12),
                child: Text(
                  isEn ? 'Select Language' : 'Choisir la langue',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                ),
              ),
              _buildPickerTile(
                label: 'Français (Canada / France)',
                isSelected: currentLang == 'fr',
                isDark: isDark,
                onTap: () {
                  ref.read(localeProvider.notifier).setLocale('fr');
                  Navigator.pop(ctx);
                },
              ),
              _buildPickerTile(
                label: 'English (US / Canada)',
                isSelected: currentLang == 'en',
                isDark: isDark,
                onTap: () {
                  ref.read(localeProvider.notifier).setLocale('en');
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPickerTile({required String label, required bool isSelected, required bool isDark, required VoidCallback onTap}) {
    return ListTile(
      title: Text(label, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.w500)),
      trailing: isSelected ? const Icon(Icons.check_rounded, color: AppTheme.primaryColor) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final currentLocale = ref.watch(localeProvider);
    final settings = ref.watch(appSettingsProvider);
    final isEn = currentLocale.languageCode == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppTheme.cardBg(isDark);
    final borderColor = AppTheme.borderColor(isDark);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEn ? 'App Preferences' : 'Préférences de l\'application',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(left: 16, right: 16, top: 12, bottom: 40),
        children: [
          // Section 1 : Affichage et Accessibilité
          SectionHeader(title: isEn ? 'DISPLAY & ACCESSIBILITY' : 'AFFICHAGE & ACCESSIBILITÉ'),
          _buildCard(
            context: context,
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              SwitchListTile(
                value: settings.seniorMode,
                onChanged: (val) {
                  ref.read(appSettingsProvider.notifier).setSeniorMode(val);
                },
                title: Text(
                  l10n?.settingSeniorMode ?? (isEn ? 'Simplified Interface (Seniors)' : 'Mode Interface Simplifiée (Aînés)'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(isDark)),
                ),
                subtitle: Text(
                  l10n?.settingSeniorModeDesc ?? (isEn ? 'Enlarges text, boosts contrast, and streamlines the interface' : 'Agrandit les textes, renforce les contrastes et simplifie l\'accueil'),
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                secondary: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.accessibility_new_rounded, color: AppTheme.primaryLightColor, size: 20),
                ),
              ),
              Divider(height: 1, indent: 56, color: borderColor),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.accentOrange.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.palette_rounded, color: AppTheme.accentOrange, size: 20),
                ),
                title: Text(
                  l10n?.settingTheme ?? (isEn ? 'Theme' : 'Thème visuel'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(isDark)),
                ),
                subtitle: Text(
                  isEn ? 'Choose between light, dark, or system mode' : 'Choisir entre mode clair, sombre ou automatique',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _getThemeLabel(themeMode, l10n, isEn),
                        style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: Colors.grey, size: 20),
                  ],
                ),
                onTap: () => _showThemePicker(context, ref, themeMode, isEn, l10n, isDark),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Section 2 : Langue
          SectionHeader(title: isEn ? 'LANGUAGE' : 'LANGUE'),
          _buildCard(
            context: context,
            cardBg: cardBg,
            borderColor: borderColor,
            children: [
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.language_rounded, color: AppTheme.primaryLightColor, size: 20),
                ),
                title: Text(
                  l10n?.settingLanguage ?? (isEn ? 'Language' : 'Langue d\'affichage'),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppTheme.textPrimary(isDark)),
                ),
                subtitle: Text(
                  isEn ? 'Application interface language' : 'Langue utilisée dans l\'application',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary(isDark)),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        currentLocale.languageCode == 'fr' ? 'Français' : 'English',
                        style: TextStyle(color: AppTheme.textSecondary(isDark), fontSize: 13, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded, color: Colors.grey, size: 20),
                  ],
                ),
                onTap: () => _showLanguagePicker(context, ref, currentLocale.languageCode, isEn, isDark),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCard({
    required BuildContext context,
    required Color cardBg,
    required Color borderColor,
    required List<Widget> children,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: AppTheme.cardDecoration(
        isDark,
        customBg: cardBg,
        customBorderColor: borderColor,
      ),
      child: ClipRRect(
        borderRadius: AppTheme.cardRadius,
        child: Column(children: children),
      ),
    );
  }
}
