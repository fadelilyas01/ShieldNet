import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shieldnet/core/widgets/face_scan_visualizer.dart';

void main() {
  Widget buildTestableWidget(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(child: child),
      ),
    );
  }

  group('FaceScanVisualizer Widget Tests', () {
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
}
