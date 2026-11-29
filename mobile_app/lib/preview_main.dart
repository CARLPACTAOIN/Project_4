// Browser preview for design review only: `flutter run -d chrome -t lib/preview_main.dart`.
// It opens a throwaway notebook in the browser's SQLite (sqflite_common_ffi_web)
// filled with sample records, and fakes the network so each sync state can be
// inspected. The Android build never imports this file.
//
// Query parameters:
//   ?screen=signin               the sign-in screen
//   ?role=operator               sign in as a Farm Operator (default: Field Enumerator)
//   ?net=offline|down|expired    how the fake sync ends (default: succeeds)
//   ?empty=1                     no farms or records
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'field_store.dart';
import 'main.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  databaseFactory = databaseFactoryFfiWebNoWebWorker;
  final query = Uri.base.queryParameters;
  if (query['screen'] == 'signin') {
    runApp(const FieldApp());
    return;
  }
  final operator = query['role'] == 'operator';
  final store = await FieldStore.open({
    'origin': 'https://preview.linang.invalid',
    'account_id': operator ? 8 : 7,
    'token': 'preview',
    'role': operator ? 'Farm Operator' : 'Field Enumerator',
  });
  final now = DateTime.now();
  await _seed(store.db, empty: query['empty'] == '1');
  await store.saveLastSynced(DateTime(now.year, now.month, now.day - 1, 16, 40));
  runApp(
    FieldApp(
      store: store,
      photoWith: (_, _) async {
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (query['net'] == 'down') throw Exception('unreachable');
        final asset = await rootBundle.load('assets/images/terraces.jpg');
        return asset.buffer.asUint8List();
      },
      syncWith: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        switch (query['net']) {
          case 'down':
            throw Exception('unreachable');
          case 'expired':
            throw ApiFailure(401, {'message': 'Session expired.'});
          case 'failed':
            throw ApiFailure(409, {'message': 'Farm name already exists.'});
        }
      },
    ),
  );
}

Future<void> _seed(Database db, {bool empty = false}) async {
  for (final table in [
    'farms',
    'records',
    'pending',
    'crops',
    'changes',
    'activities',
  ]) {
    await db.delete(table);
  }
  if (empty) return;
  final now = DateTime.now();
  String dateFromToday(int days) => DateTime(now.year, now.month, now.day + days)
      .toIso8601String()
      .substring(0, 10);
  Future<void> farm(
    String id,
    String name,
    num area,
    num lat,
    num lng,
    String accuracy, [
    String? operator,
  ]) => db.insert('farms', {
    'id': id,
    'name': name,
    'data': jsonEncode({
      'id': id,
      'name': name,
      'area': area,
      'latitude': lat,
      'longitude': lng,
      'location_accuracy': accuracy,
      'operator_name': operator,
      'enumerator_name': 'Maria Dulnuan',
    }),
  });
  await farm(
    'f1',
    'Nagacadan terrace, lot 4',
    1.8,
    16.7853,
    121.0902,
    '12.0',
    'Jose Bahatan',
  );
  await farm(
    'f2',
    'Baguinge lowland plot',
    2.4,
    16.7701,
    121.1188,
    '45.0',
    'Ana Lumauig',
  );
  await farm('f3', 'Mungayang vegetable garden', .6, 16.7598, 121.1034, '18.4');

  Future<void> crop(String id, String f, Map<String, Object?> data) =>
      db.insert('crops', {
        'id': id,
        'farm': f,
        'data': jsonEncode({'id': id, 'version': 2, ...data}),
      });
  await crop('c1', 'f1', {
    'crop_type': 'Rice',
    'variety': 'Tinawon',
    'planting_date': dateFromToday(-110),
    'expected_harvest_date': dateFromToday(3),
  });
  await crop('c2', 'f1', {
    'crop_type': 'Rice',
    'variety': 'NSIC Rc 222',
    'planting_date': '2026-09-12',
    'expected_harvest_date': '2026-12-28',
  });
  await crop('c3', 'f2', {
    'crop_type': 'Corn',
    'variety': 'Yellow hybrid',
    'planting_date': '2026-10-01',
    'expected_harvest_date': '2027-01-30',
  });

  Future<void> record(String id, String f, Map<String, Object?> data) =>
      db.insert('records', {
        'id': id,
        'farm': f,
        'data': jsonEncode({'id': id, 'version': 1, ...data}),
      });
  await record('r1', 'f1', {
    'condition': 'Healthy, growing well',
    'observed_on': dateFromToday(-5),
    'review_status': 'approved',
    'notes': 'Tillering well across the upper terraces.',
    'author_id': 7,
    'has_photo': true,
  });
  await record('r2', 'f1', {
    'condition': 'Pest damage',
    'observed_on': '2026-11-18',
    'review_status': 'needs_correction',
    'issues': 'Stem borer on the lower paddies',
    'correction_note': 'Add which paddies are affected and how many hills.',
    'author_id': 7,
  });
  await record('r3', 'f2', {
    'condition': 'Water stress',
    'observed_on': dateFromToday(-15),
    'review_status': 'needs_correction',
    'correction_note': 'Describe how far the dry patches extend.',
    'author_id': 7,
  });
  await record('r4', 'f1', {
    'condition': 'Heavy weeds',
    'observed_on': '2026-11-10',
    'review_status': 'approved',
    'version': 3,
    'author_id': 7,
  });

  await db.insert('pending', {
    'id': 'p1',
    'farm': 'f1',
    'change_id': 'x1',
    'data': jsonEncode({
      'id': 'p1',
      'condition': 'Signs of disease',
      'observed_on': dateFromToday(0),
      'issues': 'Brown spots on flag leaves',
    }),
    'state': 'pending',
    'message': '',
  });
  await db.insert('pending', {
    'id': 'r4',
    'farm': 'f1',
    'change_id': 'x2',
    'data': jsonEncode({
      'id': 'r4',
      'condition': 'Heavy weeds, cleared on the east side',
      'observed_on': '2026-11-10',
      'base_version': 1,
      '_base': {'condition': 'Heavy weeds', 'version': 1},
    }),
    'state': 'conflict',
    'message': 'This record changed on the server.',
  });

  await db.insert('activities', {
    'id': 'a1',
    'farm': 'f1',
    'data': jsonEncode({
      'id': 'a1',
      'activity_type': 'fertilization',
      'performed_on': '2026-10-02',
      'author_id': 8,
      'version': 1,
    }),
  });
  await db.insert('activities', {
    'id': 'a2',
    'farm': 'f1',
    'data': jsonEncode({
      'id': 'a2',
      'activity_type': 'harvest',
      'performed_on': '2026-11-21',
      'crop_record': 'c2',
      'quantity': '6156',
      'unit': 'kg',
      'author_id': 8,
      'version': 1,
    }),
  });
  await db.insert('changes', {
    'id': 'a3',
    'farm': 'f1',
    'kind': 'activity',
    'data': jsonEncode({
      'id': 'a3',
      'activity_type': 'irrigation',
      'performed_on': '2026-11-28',
      '_edit': false,
      'change_id': 'y1',
    }),
    'state': 'pending',
    'message': '',
  });
  await db.insert('changes', {
    'id': 'c4',
    'farm': 'f2',
    'kind': 'crop',
    'data': jsonEncode({
      'id': 'c4',
      'crop_type': 'Mung bean',
      'variety': 'Pag-asa 19',
      'planting_date': '2026-11-27',
      'expected_harvest_date': '2026-11-20',
      '_edit': false,
      'change_id': 'y2',
    }),
    'state': 'invalid',
    'message': 'expected_harvest_date: Must be on or after the planting date.',
  });
}
