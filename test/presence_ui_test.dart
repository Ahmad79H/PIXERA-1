import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pixora/core/models/telemetry.dart';
import 'package:pixora/core/theme/colors.dart';
import 'package:pixora/core/theme/theme.dart';
import 'package:pixora/features/focus/member_card.dart';
import 'package:pixora/features/settings/reliability_screen.dart';

void main() {
  test('presence ladder prioritizes locked/call over pause and permission', () {
    expect(
      memberPresenceState(null, syncEnabled: true),
      MemberPresenceState.waiting,
    );
    expect(
      memberPresenceState(
        const LiveTelemetryPayload(
          isScreenLocked: true,
          isInCall: true,
          syncPaused: true,
        ),
        syncEnabled: false,
      ),
      MemberPresenceState.onCall,
    );
    expect(
      memberPresenceState(
        const LiveTelemetryPayload(
          isScreenLocked: true,
          hasUsagePermission: false,
        ),
        syncEnabled: true,
      ),
      MemberPresenceState.locked,
    );
    expect(
      memberPresenceState(const LiveTelemetryPayload(), syncEnabled: false),
      MemberPresenceState.paused,
    );
    expect(
      memberPresenceState(
        const LiveTelemetryPayload(hasUsagePermission: false),
        syncEnabled: true,
      ),
      MemberPresenceState.permissionNeeded,
    );
    expect(
      memberPresenceState(const LiveTelemetryPayload(), syncEnabled: true),
      MemberPresenceState.unlocked,
    );
  });

  testWidgets(
    'self presence and partner stale are readable at 320dp and large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.build(AppThemeMode.light),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: Scaffold(
                body: ListView(
                  children: <Widget>[
                    MemberCard(
                      title: 'You',
                      live: const LiveTelemetryPayload(isScreenLocked: true),
                      updatedAt: DateTime.now(),
                    ),
                    MemberCard(
                      title: 'Partner',
                      isPartner: true,
                      live: const LiveTelemetryPayload(isScreenLocked: true),
                      updatedAt: DateTime.now().subtract(
                        const Duration(minutes: 3),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Last presence:'), findsOneWidget);
      expect(find.textContaining('Stale ·'), findsOneWidget);
      expect(find.text('Locked'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'vendor guidance is explicit and unsupported vendors do not get false promises',
    () {
      expect(oemGuidance('samsung'), contains('sleeping apps'));
      expect(oemGuidance('Xiaomi'), contains('Autostart'));
      expect(oemGuidance('OPPO'), contains('auto-launch'));
      expect(oemGuidance('vivo'), contains('autostart'));
      expect(oemGuidance('HUAWEI'), contains('App launch'));
      expect(oemGuidance('Google'), isNull);
    },
  );
}
