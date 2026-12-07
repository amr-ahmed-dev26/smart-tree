// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finalpro1/main.dart';

void main() {
  testWidgets('GreenSense starts with its splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(const GreenSenseApp());
    expect(find.text('GreenSense'), findsOneWidget);

    // Dispose the splash animation so it cannot leave a pending timer.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
