import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shieldnet/core/widgets/face_scan_visualizer.dart';

void main() {
  Widget buildTestableWidget(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(child: child),
      ),
    );
  }

  group('FaceScanVisualizer Widget Tests (Face ID Mode)', () {
    testWidgets('renders idle state with prompt and ready title', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.idle,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Reconnaissance Faciale Prête'), findsOneWidget);
      expect(find.byIcon(Icons.face_unlock_rounded), findsOneWidget);
    });

    testWidgets('renders scanning state with animated laser and subtitle', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.scanning,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Reconnaissance Faciale...'), findsOneWidget);
      expect(find.text('Regardez l\'écran pour déverrouiller votre session'), findsOneWidget);

      // Animation advances cleanly without throwing
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('renders success state with check icon', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.success,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Visage Authentifié'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });

    testWidgets('renders failed state with retry button and triggers callback', (tester) async {
      bool scanTriggered = false;

      await tester.pumpWidget(
        buildTestableWidget(
          FaceScanVisualizer(
            status: FaceScanStatus.failed,
            isEn: false,
            onTriggerScan: () {
              scanTriggered = true;
            },
          ),
        ),
      );

      expect(find.text('Visage Non Reconnu'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Réessayer la reconnaissance'), findsOneWidget);

      await tester.tap(find.text('Réessayer la reconnaissance'));
      await tester.pump();

      expect(scanTriggered, isTrue);
    });

    testWidgets('renders English localized text when isEn is true', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.scanning,
            isEn: true,
          ),
        ),
      );

      expect(find.text('Scanning Face...'), findsOneWidget);
      expect(find.text('Position your face in front of the screen'), findsOneWidget);
    });
  });

  group('FaceScanVisualizer Widget Tests (Fingerprint Mode - Samsung S24 / Pixel)', () {
    testWidgets('renders idle state with fingerprint icon and prompt', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.idle,
            biometricType: BiometricType.fingerprint,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Déverrouillage par Empreinte'), findsOneWidget);
      expect(find.text('Posez votre doigt sur le capteur ou appuyez ici'), findsOneWidget);
      expect(find.byIcon(Icons.fingerprint_rounded), findsOneWidget);
    });

    testWidgets('renders scanning state with fingerprint verification message', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.scanning,
            biometricType: BiometricType.fingerprint,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Vérification de l\'Empreinte...'), findsOneWidget);
      expect(find.text('Maintenez votre doigt sur le capteur...'), findsOneWidget);
      expect(find.byIcon(Icons.fingerprint_rounded), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('renders success state with fingerprint recognized title and check icon', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.success,
            biometricType: BiometricType.fingerprint,
            isEn: false,
          ),
        ),
      );

      expect(find.text('Empreinte Reconnue'), findsOneWidget);
      expect(find.text('Identité certifiée. Déverrouillage sécurisé...'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    });

    testWidgets('renders failed state with retry button in fingerprint mode', (tester) async {
      bool scanTriggered = false;

      await tester.pumpWidget(
        buildTestableWidget(
          FaceScanVisualizer(
            status: FaceScanStatus.failed,
            biometricType: BiometricType.fingerprint,
            isEn: false,
            onTriggerScan: () {
              scanTriggered = true;
            },
          ),
        ),
      );

      expect(find.text('Empreinte Non Reconnue'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Réessayer l\'empreinte'), findsOneWidget);

      await tester.tap(find.text('Réessayer l\'empreinte'));
      await tester.pump();

      expect(scanTriggered, isTrue);
    });

    testWidgets('renders English localized fingerprint text', (tester) async {
      await tester.pumpWidget(
        buildTestableWidget(
          const FaceScanVisualizer(
            status: FaceScanStatus.success,
            biometricType: BiometricType.fingerprint,
            isEn: true,
          ),
        ),
      );

      expect(find.text('Fingerprint Recognized'), findsOneWidget);
      expect(find.text('Identity confirmed. Unlocking securely...'), findsOneWidget);
    });
  });
}
