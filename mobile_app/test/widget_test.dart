import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project4/brand.dart';
import 'package:project4/detail.dart';
import 'package:project4/field_store.dart';
import 'package:project4/main.dart';
import 'package:sqflite/sqflite.dart';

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

  testWidgets('The Linang lockup paints at its intended proportions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: linangTheme(),
        home: const Row(
          children: [LinangMark(size: 44), LinangWordmark(height: 34)],
        ),
      ),
    );
    expect(find.bySemanticsLabel('Linang'), findsNWidgets(2));
    expect(tester.getSize(find.byType(LinangMark)), const Size(44, 44));
    final word = tester.getSize(find.byType(LinangWordmark));
    expect(word.height, 34);
    expect(word.width, closeTo(34 * 2734 / 952, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'An observation returned for correction shows the note and offers a fix',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: linangTheme(),
          home: const ObservationDetail(
            data: {
              'id': 'r2',
              'condition': 'Pest damage',
              'observed_on': '2026-11-18',
              'review_status': 'needs_correction',
              'correction_note': 'Add which paddies are affected.',
              'version': 2,
            },
            status: Text('Needs correction'),
            canEdit: true,
          ),
        ),
      );
      expect(
        find.text('Reviewer: Add which paddies are affected.'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(find.text('No photo'), 200);
    expect(find.text('No photo'), findsOneWidget);
      expect(find.text('Correct observation'), findsOneWidget);
    },
  );

  testWidgets('A photo that cannot load explains how to see it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ObservationDetail(
          data: const {'id': 'r1', 'condition': 'Healthy', 'version': 1},
          status: const Text('Approved'),
          loadPhoto: () => Future.error(Exception('offline')),
        ),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Photo not loaded'), 200);
    expect(find.text('Photo not loaded'), findsOneWidget);
    expect(find.text('Correct observation'), findsNothing);
  });

  for (final (description, review, pendingFix, role, visible) in [
    ('with a return', 'needs_correction', false, 'Field Enumerator', true),
    ('without a return', 'approved', false, 'Field Enumerator', false),
    ('with a queued fix', 'needs_correction', true, 'Field Enumerator', false),
    ('for a farm operator', 'needs_correction', false, 'Farm Operator', false),
  ]) {
    testWidgets('Returned for correction on home $description', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const connectivity = MethodChannel('dev.fluttercommunity.plus/connectivity');
      const events = MethodChannel('dev.fluttercommunity.plus/connectivity_status');
      messenger.setMockMethodCallHandler(connectivity, (_) async => ['none']);
      messenger.setMockMethodCallHandler(events, (_) async => null);
      addTearDown(() {
        messenger.setMockMethodCallHandler(connectivity, null);
        messenger.setMockMethodCallHandler(events, null);
      });
      final now = DateTime.now();
      final lastSync = DateTime(now.year, now.month, now.day - 1, 16, 40);
      final db = _NotebookDatabase({
        'farms': [
          {'id': 'f1', 'name': 'Terrace farm'},
        ],
        'records': [
          {
            'id': 'r1',
            'farm': 'f1',
            'data': jsonEncode({
              'id': 'r1',
              'author_id': 7,
              'condition': 'Pest damage',
              'observed_on': '2026-11-18',
              'version': 2,
              'review_status': review,
              'correction_note': 'Identify which paddies are affected.',
            }),
          },
        ],
        'pending': [
          if (pendingFix) {'id': 'r1', 'farm': 'f1', 'state': 'pending'},
        ],
        'metadata': [
          {'value': lastSync.toUtc().toIso8601String()},
        ],
      });
      final store = FieldStore('https://example.invalid', 7, '', db, role);
      addTearDown(store.client.close);
      await tester.pumpWidget(FieldApp(store: store));
      await tester.pumpAndSettle();
      expect(find.text('Your farms'), findsOneWidget);
      expect(
        find.text('Returned for correction (1)'),
        visible ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('Last synced yesterday, 16:40', findRichText: true),
        findsOneWidget,
      );
      if (visible) {
        final note = find.text('Reviewer: Identify which paddies are affected.');
        expect(tester.widget<Text>(note).maxLines, 2);
        expect(tester.widget<Text>(note).overflow, TextOverflow.ellipsis);
        await tester.ensureVisible(find.text('Pest damage'));
        await tester.tap(find.text('Pest damage'));
        await tester.pumpAndSettle();
        expect(find.byType(ObservationDetail), findsOneWidget);
        expect(find.text('Correct observation'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Terrace farm'), findsOneWidget);
        expect(find.text('Pest damage'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}

class _NotebookDatabase extends Fake implements Database {
  _NotebookDatabase(this.tables);

  final Map<String, List<Map<String, Object?>>> tables;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async => tables[table] ?? [];
}
