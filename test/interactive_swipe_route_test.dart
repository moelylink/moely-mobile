import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/utils/interactive_swipe_route.dart';

void main() {
  for (final action in ['cancel', 'second finger', 'release', 'interrupt']) {
    testWidgets('interactive back: $action', (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          home: const Scaffold(body: Text('root')),
        ),
      );
      final route = InteractiveSwipePageRoute<void>(
        enableSwipeBackGesture: true,
        builder: (_) => const Scaffold(body: Text('detail')),
      );
      nav.currentState!.push(route);
      await tester.pumpAndSettle();
      final pointer = await tester.startGesture(const Offset(80, 100));
      await pointer.moveBy(Offset(action == 'interrupt' ? 80 : 320, 0));
      await tester.pump();
      expect(route.isSwipingBack, isTrue);
      if (action == 'release') {
        await pointer.up();
      } else if (action == 'second finger') {
        final second = await tester.startGesture(const Offset(500, 150));
        await second.up();
        await pointer.up();
      } else {
        await pointer.cancel();
        if (action == 'interrupt') {
          await tester.pump(const Duration(milliseconds: 16));
          final second = await tester.startGesture(const Offset(200, 100));
          await second.moveBy(const Offset(40, 0));
          await tester.pump();
          await second.cancel();
        }
      }
      await tester.pumpAndSettle();
      expect(route.isCurrent, action != 'release');
      expect(nav.currentState!.userGestureInProgress, false);
      if (action != 'release') expect(route.swipeProgress, 0.0);
    });
  }
}
