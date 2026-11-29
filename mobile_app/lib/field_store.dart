import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;

class ApiFailure implements Exception {
  final int status;
  final Json body;
  ApiFailure(this.status, this.body);
  @override
  String toString() => [
    body['message'] ?? 'Server error ($status)',
    if (body['fields'] is Map)
      ...(body['fields'] as Map).entries.map(
        (e) => '${e.key}: ${(e.value as List).join(', ')}',
      ),
  ].join('\n');
}

class FieldStore {
  static const vault = FlutterSecureStorage();
  static const _createMetadata =
      'CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL)';
  static const _lastSyncedKey = 'last_synced';
  final String origin;
  final int account;
  final String token;
  final Database db;
  final String role;
  final http.Client client = http.Client();
  bool closed = false;
  FieldStore(this.origin, this.account, this.token, this.db, this.role);

  static Future<FieldStore?> restore() async {
    final raw = await vault.read(key: 'session');
    return raw == null ? null : open(jsonDecode(raw));
  }

  static Future<FieldStore> open(Json session) async {
    final origin = session['origin'] as String;
    final account = session['account_id'] as int;
    final key = base64Url.encode(utf8.encode(origin));
    final db = await openDatabase(
      '${await getDatabasesPath()}/field-$key-$account.db',
      version: 5,
      onCreate: (db, version) async {
        await db.execute(_createMetadata);
        await db.execute(
          'CREATE TABLE activities(id TEXT PRIMARY KEY, farm TEXT NOT NULL, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE changes(id TEXT PRIMARY KEY, farm TEXT NOT NULL, kind TEXT NOT NULL, data TEXT NOT NULL, state TEXT NOT NULL, message TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE crops(id TEXT PRIMARY KEY, farm TEXT NOT NULL, data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE farms(id TEXT PRIMARY KEY,name TEXT NOT NULL,data TEXT)',
        );
        await db.execute(
          'CREATE TABLE records(id TEXT PRIMARY KEY,farm TEXT NOT NULL,data TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE pending(id TEXT PRIMARY KEY,farm TEXT NOT NULL,change_id TEXT NOT NULL,data TEXT NOT NULL,photo BLOB,state TEXT NOT NULL,message TEXT NOT NULL)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 5) await db.execute(_createMetadata);
        if (oldVersion < 4) {
          await db.execute(
            'CREATE TABLE activities(id TEXT PRIMARY KEY, farm TEXT NOT NULL, data TEXT NOT NULL)',
          );
        }
        if (oldVersion < 2) {
          await db.execute(
            'CREATE TABLE changes(id TEXT PRIMARY KEY, farm TEXT NOT NULL, kind TEXT NOT NULL, data TEXT NOT NULL, state TEXT NOT NULL, message TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE crops(id TEXT PRIMARY KEY, farm TEXT NOT NULL, data TEXT NOT NULL)',
          );
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE farms ADD COLUMN data TEXT');
        }
      },
    );
    return FieldStore(
      origin,
      account,
      session['token'],
      db,
      session['role'] ?? 'Field Enumerator',
    );
  }

  static Future<FieldStore> login(
    String address,
    String username,
    String password,
  ) async {
    final uri = Uri.parse(address.trim());
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException(
        'Enter the HTTPS address of the Django server.',
      );
    }
    final response = await http
        .post(
          Uri.parse('${uri.origin}/api/v1/auth/login/'),
          headers: {'ngrok-skip-browser-warning': '1'},
          body: {'username': username, 'password': password},
        )
        .timeout(const Duration(seconds: 20));
    final data = decode(response);
    data['origin'] = uri.origin;
    final store = await open(data);
    await vault.write(key: 'session', value: jsonEncode(data));
    return store;
  }

  Future<DateTime?> readLastSynced() async {
    final rows = await db.query(
      'metadata',
      columns: ['value'],
      where: 'key=?',
      whereArgs: [_lastSyncedKey],
    );
    return rows.isEmpty ? null : DateTime.tryParse(rows.single['value'] as String);
  }

  Future<void> saveLastSynced(DateTime time) async {
    await db.insert('metadata', {
      'key': _lastSyncedKey,
      'value': time.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Json decode(http.Response response) {
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode >= 400) {
      throw ApiFailure(response.statusCode, decoded as Json);
    }
    return decoded as Json;
  }

  Map<String, String> get headers => {
    'Authorization': 'Bearer $token',
    'ngrok-skip-browser-warning': '1',
  };
  Future<Json> get(String path) async => decode(
    await client
        .get(Uri.parse('$origin/api/v1/$path'), headers: headers)
        .timeout(const Duration(seconds: 20)),
  );

  /// The stored photo of one observation. Needs a connection; the caller
  /// keeps its own copy for the rest of the session.
  Future<Uint8List> photo(Object? farm, Object? record) async {
    final response = await client
        .get(
          Uri.parse(
            '$origin/api/v1/farms/$farm/field-observations/$record/photo/',
          ),
          headers: headers,
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode >= 400) decode(response);
    return response.bodyBytes;
  }

  Future<List<Json>> pages(String path) async {
    final results = <Json>[];
    var next = path;
    while (true) {
      final page = await get(next);
      results.addAll((page['results'] as List).cast<Json>());
      if (page['next'] == null) {
        return results;
      }
      final query = Uri.parse(page['next']).query;
      next = '${path.split('?').first}?$query';
    }
  }

  Future<void> save(String farm, Json data, Uint8List? photo) async {
    await db.insert('pending', {
      'id': data['id'],
      'farm': farm,
      'change_id': const Uuid().v4(),
      'data': jsonEncode(data),
      'photo': photo,
      'state': 'pending',
      'message': '',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> revoke(Transaction txn, Object? farmId) async {
    await txn.delete('farms', where: 'id=?', whereArgs: [farmId]);
    await txn.delete('records', where: 'farm=?', whereArgs: [farmId]);
    await txn.delete('crops', where: 'farm=?', whereArgs: [farmId]);
    await txn.delete('activities', where: 'farm=?', whereArgs: [farmId]);
    await txn.update(
      'changes',
      {'state': 'blocked', 'message': 'Farm access removed.'},
      where: 'farm=?',
      whereArgs: [farmId],
    );
    await txn.update(
      'pending',
      {'state': 'blocked', 'message': 'Farm access removed.'},
      where: 'farm=?',
      whereArgs: [farmId],
    );
  }

  Future<void> sync() async {
    final scope = (await get('sync/scope/'))['farm_ids'] as List;
    for (final row in await db.query(
      'changes',
      where: "kind='farm' AND state IN ('pending','retry')",
    )) {
      await db.update(
        'changes',
        {'state': 'retry'},
        where: 'id=?',
        whereArgs: [row['id']],
      );
      final data = jsonDecode(row['data'] as String) as Json;
      final edit = data.remove('_edit') == true;
      if (edit && !scope.contains(row['farm'])) {
        await db.transaction((txn) => revoke(txn, row['farm']));
        continue;
      }
      final uri = Uri.parse(
        '$origin/api/v1/farms/${edit ? "${row['id']}/" : ''}',
      );
      final request = http.Request(edit ? 'PATCH' : 'POST', uri)
        ..headers.addAll({...headers, 'Content-Type': 'application/json'})
        ..body = jsonEncode(data);
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
      try {
        decode(response);
        scope.add(row['id']);
        await db.delete('changes', where: 'id=?', whereArgs: [row['id']]);
      } on ApiFailure catch (e) {
        if (e.status == 401 || e.status >= 500) rethrow;
        if (e.body['code'] == 'farm_access_lost') {
          await db.transaction((txn) => revoke(txn, row['farm']));
          continue;
        }
        await db.update(
          'changes',
          {'state': 'invalid', 'message': e.toString()},
          where: 'id=?',
          whereArgs: [row['id']],
        );
      }
    }
    if (closed) return;
    await db.transaction((txn) async {
      for (final row in await txn.query('farms')) {
        final localFarm = await txn.query(
          'changes',
          where: "id=? AND kind='farm'",
          whereArgs: [row['id']],
        );
        if (!scope.contains(row['id']) && localFarm.isEmpty) {
          await revoke(txn, row['id']);
        }
      }
    });
    final farms = await pages('farms/');
    for (final farm in farms) {
      final local = await db.query(
        'changes',
        where: "id=? AND kind='farm'",
        whereArgs: [farm['id']],
      );
      if (local.isNotEmpty) continue;
      await db.insert('farms', {
        'id': farm['id'],
        'name': farm['name'],
        'data': jsonEncode(farm),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    for (final row in await db.query(
      'changes',
      where: "kind='crop' AND state IN ('pending','retry')",
    )) {
      if (!scope.contains(row['farm'])) {
        final localFarm = await db.query(
          'changes',
          where: "id=? AND kind='farm'",
          whereArgs: [row['farm']],
        );
        if (localFarm.isNotEmpty) continue;
        await db.update(
          'changes',
          {'state': 'blocked', 'message': 'Farm access removed.'},
          where: 'id=?',
          whereArgs: [row['id']],
        );
        continue;
      }
      await db.update(
        'changes',
        {'state': 'retry'},
        where: 'id=?',
        whereArgs: [row['id']],
      );
      final data = jsonDecode(row['data'] as String) as Json;
      final edit = data.remove('_edit') == true;
      final uri = Uri.parse(
        '$origin/api/v1/farms/${row['farm']}/crops/${edit ? "${row['id']}/" : ''}',
      );
      final request = http.Request(edit ? 'PATCH' : 'POST', uri)
        ..headers.addAll({...headers, 'Content-Type': 'application/json'})
        ..body = jsonEncode(data);
      try {
        decode(
          await client
              .send(request)
              .then(http.Response.fromStream)
              .timeout(const Duration(seconds: 20)),
        );
        await db.delete('changes', where: 'id=?', whereArgs: [row['id']]);
      } on ApiFailure catch (e) {
        if (e.status == 401 || e.status >= 500) rethrow;
        if (e.body['code'] == 'farm_access_lost') {
          await db.transaction((txn) => revoke(txn, row['farm']));
          continue;
        }
        await db.update(
          'changes',
          {
            'state': e.body['code'] == 'version_conflict'
                ? 'conflict'
                : 'invalid',
            'message': e.toString(),
          },
          where: 'id=?',
          whereArgs: [row['id']],
        );
      }
    }
    for (final row in await db.query(
      'changes',
      where: "kind='activity' AND state IN ('pending','retry')",
    )) {
      if (!scope.contains(row['farm'])) {
        await db.transaction((txn) => revoke(txn, row['farm']));
        continue;
      }
      await db.update(
        'changes',
        {'state': 'retry'},
        where: 'id=?',
        whereArgs: [row['id']],
      );
      final data = jsonDecode(row['data'] as String) as Json;
      final edit = data.remove('_edit') == true;
      data.remove('_base');
      final request =
          http.Request(
              edit ? 'PATCH' : 'POST',
              Uri.parse(
                '$origin/api/v1/farms/${row['farm']}/field-activities/${edit ? "${row['id']}/" : ''}',
              ),
            )
            ..headers.addAll({...headers, 'Content-Type': 'application/json'})
            ..body = jsonEncode(data);
      try {
        final ack = decode(
          await client
              .send(request)
              .then(http.Response.fromStream)
              .timeout(const Duration(seconds: 20)),
        );
        if (ack['change_id'] != data['change_id'] ||
            ack['record_id'] != row['id']) {
          throw const FormatException('Unexpected upload acknowledgment.');
        }
        final current = await get(
          "farms/${row['farm']}/field-activities/${row['id']}/",
        );
        await db.transaction((txn) async {
          await txn.insert('activities', {
            'id': row['id'],
            'farm': row['farm'],
            'data': jsonEncode(current),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          await txn.delete(
            'changes',
            where: 'id=? AND data=?',
            whereArgs: [row['id'], row['data']],
          );
        });
      } on ApiFailure catch (e) {
        if (e.status == 401 || e.status >= 500) rethrow;
        if (e.body['code'] == 'farm_access_lost') {
          await db.transaction((txn) => revoke(txn, row['farm']));
          continue;
        }
        await db.update(
          'changes',
          {
            'state': e.body['code'] == 'version_conflict'
                ? 'conflict'
                : e.body['code'] == 'validation_error'
                ? 'invalid'
                : 'restricted',
            'message': e.toString(),
          },
          where: 'id=?',
          whereArgs: [row['id']],
        );
        if (e.body['current'] != null) {
          await db.insert('activities', {
            'id': row['id'],
            'farm': row['farm'],
            'data': jsonEncode(e.body['current']),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    }
    for (final row in await db.query(
      'pending',
      where: "state IN ('pending','retry','upload_failed')",
    )) {
      if (closed) return;
      final key = [row['change_id']];
      if (!scope.contains(row['farm'])) continue;
      final changed = await db.update(
        'pending',
        {'state': 'retry'},
        where: 'change_id=?',
        whereArgs: key,
      );
      if (changed == 0) continue;
      final data = jsonDecode(row['data'] as String) as Json;
      data.remove('_base');
      final cropId = data['crop_record'];
      if (cropId != null &&
          cropId != '' &&
          (await db.query(
            'changes',
            where: 'id=?',
            whereArgs: [cropId],
          )).isNotEmpty) {
        continue;
      }
      final edit = data.containsKey('base_version');
      final path =
          "farms/${row['farm']}/field-observations/${edit ? "${row['id']}/" : ''}";
      final req = http.MultipartRequest(
        edit ? 'PATCH' : 'POST',
        Uri.parse('$origin/api/v1/$path'),
      )..headers.addAll(headers);
      req.fields.addAll(
        {
          ...data,
          'change_id': row['change_id'],
        }.map((k, v) => MapEntry(k, v.toString())),
      );
      if (row['photo'] != null) {
        req.files.add(
          http.MultipartFile.fromBytes(
            'photo',
            row['photo'] as Uint8List,
            filename: 'field.jpg',
          ),
        );
      }
      try {
        final response = await client
            .send(req)
            .then(http.Response.fromStream)
            .timeout(const Duration(seconds: 40));
        final ack = decode(response);
        if (ack['change_id'] != row['change_id'] ||
            ack['record_id'] != row['id']) {
          throw const FormatException('Unexpected upload acknowledgment.');
        }
        // Fetch the acknowledged record before removing its durable local copy.
        final current = await get(
          "farms/${row['farm']}/field-observations/${row['id']}/",
        );
        await db.transaction((txn) async {
          await txn.insert('records', {
            'id': row['id'],
            'farm': row['farm'],
            'data': jsonEncode(current),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          await txn.delete('pending', where: 'change_id=?', whereArgs: key);
        });
      } on ApiFailure catch (e) {
        if (e.body['code'] == 'photo_unavailable') {
          await db.update(
            'pending',
            {
              'state': 'upload_failed',
              'message': 'Photo upload failed. Saved for retry.',
            },
            where: 'change_id=?',
            whereArgs: key,
          );
          rethrow;
        }
        if (e.status == 401 || e.status >= 500) rethrow;
        final code = e.body['code'];
        if (code == 'farm_access_lost') {
          await db.transaction((txn) => revoke(txn, row['farm']));
        } else {
          await db.update(
            'pending',
            {
              'state': code == 'version_conflict'
                  ? 'conflict'
                  : code == 'validation_error'
                  ? 'invalid'
                  : 'restricted',
              'message': e.toString(),
            },
            where: 'change_id=?',
            whereArgs: key,
          );
          if (e.body['current'] != null) {
            await db.insert('records', {
              'id': row['id'],
              'farm': row['farm'],
              'data': jsonEncode(e.body['current']),
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      }
    }
    for (final farm in await db.query('farms')) {
      if (closed) return;
      if (!scope.contains(farm['id'])) continue;
      final crops = await pages("farms/${farm['id']}/crops/");
      final activities = await pages("farms/${farm['id']}/field-activities/");
      await db.transaction((txn) async {
        await txn.delete(
          'activities',
          where: 'farm=?',
          whereArgs: [farm['id']],
        );
        for (final activity in activities) {
          await txn.insert('activities', {
            'id': activity['id'],
            'farm': farm['id'],
            'data': jsonEncode(activity),
          });
        }
      });
      await db.transaction((txn) async {
        await txn.delete('crops', where: 'farm=?', whereArgs: [farm['id']]);
        for (final crop in crops) {
          await txn.insert('crops', {
            'id': crop['id'],
            'farm': farm['id'],
            'data': jsonEncode(crop),
          });
        }
      });
      final records = await pages("farms/${farm['id']}/field-observations/");
      await db.transaction((txn) async {
        await txn.delete('records', where: 'farm=?', whereArgs: [farm['id']]);
        for (final record in records) {
          await txn.insert('records', {
            'id': record['id'],
            'farm': farm['id'],
            'data': jsonEncode(record),
          });
        }
      });
    }
  }

  Future<void> logout() async {
    closed = true;
    try {
      await client
          .post(Uri.parse('$origin/api/v1/auth/logout/'), headers: headers)
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
    client.close();
    await db.delete('metadata', where: 'key=?', whereArgs: [_lastSyncedKey]);
    await vault.delete(key: 'session');
    await db.close();
  }
}
