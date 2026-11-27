import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project4/main.dart';

void main() {
  testWidgets('An observation needs a condition before saving', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ObservationForm()));
    await tester.ensureVisible(find.text('Save observation'));
    await tester.tap(find.text('Save observation'));
    await tester.pump();
    expect(
      find.text('Enter a condition of 1 to 160 characters.'),
      findsOneWidget,
    );
  });
}
