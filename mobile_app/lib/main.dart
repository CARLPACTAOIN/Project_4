import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sqflite/sqflite.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import 'brand.dart';
import 'detail.dart';
import 'field_logic.dart';
import 'field_store.dart';
import 'forms.dart';
import 'sign_in.dart';
import 'ui.dart';

export 'forms.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldApp());
}

const server = String.fromEnvironment(
  'API_ORIGIN',
  defaultValue: 'https://satisfactory-flo-inarguably.ngrok-free.dev',
);

class FieldApp extends StatelessWidget {
  const FieldApp({super.key, this.store, this.syncWith, this.photoWith});

  /// An already-open notebook, used by the browser preview.
  final FieldStore? store;
  final Future<void> Function(FieldStore store)? syncWith;
  final Future<Uint8List> Function(Object? farm, Object? record)? photoWith;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Linang',
    theme: linangTheme(),
    debugShowCheckedModeBanner: false,
    home: Notebook(store: store, syncWith: syncWith, photoWith: photoWith),
  );
}

enum SyncPhase { idle, syncing, synced, offline, unreachable, failed, expired }

class Notebook extends StatefulWidget {
  const Notebook({super.key, this.store, this.syncWith, this.photoWith});
  final FieldStore? store;
  final Future<void> Function(FieldStore store)? syncWith;
  final Future<Uint8List> Function(Object? farm, Object? record)? photoWith;
  @override
  State<Notebook> createState() => _Notebook();
}

class _Notebook extends State<Notebook> with WidgetsBindingObserver {
  FieldStore? store;
  final username = TextEditingController(), password = TextEditingController();
  StreamSubscription<List<ConnectivityResult>>? connection;
  Timer? retry;
  bool loading = true, busy = false, editing = false, queue = false;
  String status = '';
  SyncPhase phase = SyncPhase.idle;
  DateTime? lastSynced;
  Json? farm;
  int farmTab = 1;
  List<Json> farms = [], records = [], pending = [], crops = [], changes = [];
  List<Json> activities = [];
  Coordinates? devicePosition;
  bool locatingFarms = false, requestedFarmLocation = false;

  /// Photos fetched this session, keyed by record and version, so reopening a
  /// record doesn't download it again.
  final photos = <String, Uint8List>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    initialize();
  }

  Future<void> initialize() async {
    try {
      store = widget.store ?? await FieldStore.restore();
      lastSynced = await store?.readLastSynced();
      await refresh();
    } catch (e) {
      status = 'Could not open the notebook. $e';
    }
    if (!mounted) return;
    setState(() => loading = false);
    connection = Connectivity().onConnectivityChanged.listen((values) {
      if (!values.contains(ConnectivityResult.none)) {
        sync();
      }
    });
    await sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(refreshFarmLocation());
      sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    connection?.cancel();
    retry?.cancel();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  void notify(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> refresh() async {
    final s = store;
    if (s == null) return;
    final f = await s.db.query('farms', orderBy: 'name');
    final r = await s.db.query('records', orderBy: 'rowid DESC');
    final p = await s.db.query('pending', orderBy: 'rowid DESC');
    final c = await s.db.query('crops');
    final q = await s.db.query('changes');
    final a = await s.db.query('activities');
    if (!mounted || s != store) return;
    setState(() {
      farms = f;
      records = r;
      pending = p;
      crops = c;
      changes = q;
      activities = a;
      if (farm != null) {
        final matching = f.where((x) => x['id'] == farm!['id']);
        farm = matching.isEmpty ? null : matching.first;
      }
    });
    unawaited(refreshFarmLocation());
  }

  Future<void> refreshFarmLocation() async {
    final s = store;
    if (s == null || farms.isEmpty || locatingFarms || widget.store != null) {
      return;
    }
    locatingFarms = true;
    void updatePosition(Position? position) {
      final coordinates = position == null
          ? null
          : (latitude: position.latitude, longitude: position.longitude);
      if (mounted && store == s && devicePosition != coordinates) {
        setState(() => devicePosition = coordinates);
      }
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        updatePosition(null);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied &&
          !requestedFarmLocation &&
          mounted &&
          store == s &&
          !editing) {
        requestedFarmLocation = true;
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        updatePosition(null);
        return;
      }
      if (!kIsWeb) {
        try {
          final last = await Geolocator.getLastKnownPosition();
          if (last != null) updatePosition(last);
        } catch (_) {
          // A cached fix is optional, and unsupported on some platforms.
        }
      }
      if (!mounted || store != s) return;
      updatePosition(
        await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            timeLimit: Duration(seconds: 10),
          ),
        ),
      );
    } catch (_) {
      // Keep any available fix when the optional location update fails.
    } finally {
      locatingFarms = false;
    }
  }

  Future<void> login() async {
    if (username.text.trim().isEmpty || password.text.isEmpty) {
      setState(() => status = 'Enter your username and password.');
      return;
    }
    setState(() {
      busy = true;
      status = '';
    });
    try {
      store = await FieldStore.login(
        server,
        username.text.trim(),
        password.text,
      );
      lastSynced = await store?.readLastSynced();
      password.clear();
      await refresh();
    } on ApiFailure catch (e) {
      status = e.status == 400 || e.status == 401
          ? 'That username and password don\'t match a field account. Check both and try again.'
          : e.toString();
    } on FormatException catch (e) {
      status = e.message;
    } catch (e) {
      status = 'Can\'t reach the Linang server. Check your connection and try again.';
    }
    if (!mounted) return;
    setState(() => busy = false);
    await sync();
  }

  Future<void> logout() async {
    final s = store;
    if (s == null || busy) return;
    setState(() => busy = true);
    retry?.cancel();
    await s.logout();
    if (!mounted) return;
    setState(() {
      store = null;
      farm = null;
      queue = false;
      farms = [];
      devicePosition = null;
      records = [];
      pending = [];
      crops = [];
      changes = [];
      activities = [];
      busy = false;
      status = '';
      phase = SyncPhase.idle;
      lastSynced = null;
      photos.clear();
    });
  }

  Future<void> sync() async {
    final s = store;
    if (s == null || busy || editing) return;
    retry?.cancel();
    final networks = await Connectivity().checkConnectivity();
    if (!mounted || store != s || busy || editing) return;
    if (networks.contains(ConnectivityResult.none)) {
      setState(() {
        phase = SyncPhase.offline;
        status = 'Offline. Work saved on this device.';
      });
      return;
    }
    setState(() {
      busy = true;
      phase = SyncPhase.syncing;
      status = 'Syncing…';
    });
    try {
      await (widget.syncWith ?? (FieldStore s) => s.sync())(s);
      final syncedAt = DateTime.now();
      await s.saveLastSynced(syncedAt);
      status = 'Up to date';
      phase = SyncPhase.synced;
      lastSynced = syncedAt;
    } on ApiFailure catch (e) {
      status = e.status == 401
          ? 'Session expired. Sign out and sign in again with the same account.'
          : e.toString();
      phase = e.status == 401 ? SyncPhase.expired : SyncPhase.failed;
      if (e.status >= 500) {
        scheduleRetry();
      }
    } catch (e) {
      status = 'Offline or server unavailable. Work saved on this device.';
      phase = SyncPhase.unreachable;
      scheduleRetry();
    } finally {
      await refresh();
      if (mounted) setState(() => busy = false);
    }
  }

  void scheduleRetry() {
    retry = Timer(const Duration(seconds: 30), sync);
  }

  Future<void> compose(String farmId, {Json? local, Json? remote}) async {
    if (busy || editing) return;
    editing = true;
    try {
      final data = local != null ? jsonDecode(local['data']) as Json : remote;
      final reapply = local?['state'] == 'conflict' && remote != null;
      final base = reapply || local == null ? remote : data?['_base'];
      final draft = reapply ? <String, dynamic>{...remote} : data;
      if (reapply && data != null) {
        for (final field in ['condition', 'observed_on', 'issues', 'notes']) {
          if (data[field] != data['_base']?[field]) draft![field] = data[field];
        }
      }
      final result = await Navigator.push<Json>(
        context,
        MaterialPageRoute(
          builder: (_) => ObservationForm(
            data: draft,
            photo: local?['photo'],
            hasPhoto: remote?['has_photo'] == true,
            error: local?['message'],
            crops: [
              ...crops
                  .where((c) => c['farm'] == farmId)
                  .map((c) => jsonDecode(c['data']) as Json),
              ...changes
                  .where((c) => c['farm'] == farmId && c['kind'] == 'crop')
                  .map((c) => jsonDecode(c['data']) as Json),
            ],
          ),
        ),
      );
      if (result != null && mounted) {
        final photo = result.remove('photo') as Uint8List?;
        await store!.save(farmId, {
          'id': data?['id'] ?? const Uuid().v4(),
          if (base != null) ...{'base_version': base['version'], '_base': base},
          ...result,
        }, photo);
        await refresh();
        notify('Observation saved on this phone.');
      }
    } finally {
      editing = false;
    }
    await sync();
  }

  Future<void> addFarm({Json? current}) async {
    if (current != null) {
      final rows = await store!.db.query(
        'changes',
        where: 'id=? AND state=?',
        whereArgs: [current['id'], 'retry'],
      );
      if (rows.isNotEmpty) {
        notify('Sync the farm before editing it.');
        return;
      }
    }
    if (!mounted) return;
    editing = true;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => FarmForm(data: current)),
    );
    if (result == null) {
      editing = false;
      return;
    }
    final id = current?['id'] ?? const Uuid().v4();
    final existing = await store!.db.query(
      'changes',
      where: 'id=?',
      whereArgs: [id],
    );
    final edit = existing.isNotEmpty
        ? jsonDecode(existing.first['data'] as String)['_edit'] == true
        : current != null;
    final data = {'id': id, ...result, '_edit': edit};
    await store!.db.transaction((txn) async {
      await txn.insert('farms', {
        'id': id,
        'name': data['name'],
        // Who is assigned comes from the server; keep showing it until the
        // next sync refreshes the farm.
        'data': jsonEncode({
          'operator_name': current?['operator_name'],
          'enumerator_name': current?['enumerator_name'],
          ...data,
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await txn.insert('changes', {
        'id': id,
        'farm': id,
        'kind': 'farm',
        'data': jsonEncode(data),
        'state': 'pending',
        'message': '',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    await refresh();
    notify('Farm saved on this phone.');
    editing = false;
    await sync();
  }

  Future<void> editCrop({Json? data}) async {
    editing = true;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(builder: (_) => CropForm(data: data)),
    );
    if (result == null) {
      editing = false;
      return;
    }
    final id = data?['id'] ?? const Uuid().v4();
    final existing = await store!.db.query(
      'changes',
      where: 'id=?',
      whereArgs: [id],
    );
    final edit = existing.isNotEmpty
        ? (jsonDecode(existing.first['data'] as String)['_edit'] == true)
        : data != null;
    await store!.db.insert('changes', {
      'id': id,
      'farm': farm!['id'],
      'kind': 'crop',
      'data': jsonEncode({
        'id': id,
        ...result,
        '_edit': edit,
        'change_id': const Uuid().v4(),
        if (edit) 'base_version': data?['version'] ?? data?['base_version'],
      }),
      'state': 'pending',
      'message': '',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await refresh();
    notify('Crop record saved on this phone.');
    editing = false;
    await sync();
  }

  Future<void> editActivity({Json? data, Json? local, Json? latest}) async {
    if (busy || editing) return;
    editing = true;
    final draft = local == null ? data : jsonDecode(local['data']) as Json;
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => ActivityForm(
          data: draft,
          crops: crops
              .where((c) => c['farm'] == farm!['id'])
              .map((c) => jsonDecode(c['data']) as Json)
              .toList(),
        ),
      ),
    );
    if (result != null) {
      final id = draft?['id'] ?? const Uuid().v4();
      final isEdit = local != null ? (draft?['_edit'] == true) : (data != null);
      await store!.db.insert('changes', {
        'id': id,
        'farm': farm!['id'],
        'kind': 'activity',
        'data': jsonEncode({
          'id': id,
          ...result,
          '_edit': isEdit,
          'change_id': const Uuid().v4(),
          if (isEdit)
            'base_version':
                latest?['version'] ??
                draft?['version'] ??
                draft?['base_version'],
        }),
        'state': 'pending',
        'message': '',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await refresh();
      notify('Activity saved on this phone.');
    }
    editing = false;
    await sync();
  }

  // ---------------------------------------------------------------- rows

  Widget activityRow(
    Json data, {
    Json? local,
    HarvestTotals? cropHarvest,
    Object? farmArea,
  }) {
    final matches = activities.where((r) => r['id'] == data['id']);
    final latest = matches.isEmpty
        ? null
        : jsonDecode(matches.first['data']) as Json;
    final state = local?['state'];
    final canEdit =
        store!.role == 'Farm Operator' &&
        (local != null || data['author_id'] == store!.account) &&
        !['retry', 'blocked', 'restricted'].contains(state);
    final label = activityTypes[data['activity_type']] ?? data['activity_type'];
    final harvest = data['activity_type'] == 'harvest';
    final perHectare = kilogramsPerHectare(cropHarvest, farmArea);
    final formattedYield = perHectare == null
        ? null
        : MaterialLocalizations.of(context).formatDecimal(perHectare.round());
    final (stateText, tone) = changeLabel(state);
    return RecordRow(
      leading: _TypeIcon(activityIcons[data['activity_type']]),
      title: harvest
          ? '$label, ${_quantity(data['quantity'])} ${unitLabel(data['unit'])}'
          : '$label',
      meta: [
        formatDate(data['performed_on']),
        if (formattedYield != null) 'Crop cycle yield: $formattedYield kg/ha',
        if (cropHarvest != null && cropHarvest.sacks > 0)
          'Crop cycle total: ${_quantity(cropHarvest.sacks)} sacks',
        humanize(local?['message']),
      ],
      status: state == null ? null : StatusLabel(stateText, tone: tone),
      trailing: canEdit ? const _EditHint() : const SizedBox.shrink(),
      onTap: canEdit
          ? () => editActivity(
              data: data,
              local: local,
              latest: state == 'conflict' ? latest : null,
            )
          : null,
      body: state == 'conflict'
          ? _ConflictPanel(
              server: latest == null
                  ? null
                  : '${activityTypes[latest['activity_type']]}, ${formatDate(latest['performed_on'])}${latest['quantity'] == null ? '' : ', ${_quantity(latest['quantity'])} ${unitLabel(latest['unit'])}'}',
              actions: [
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await store!.db.delete(
                            'changes',
                            where: 'id=?',
                            whereArgs: [local!['id']],
                          );
                          await refresh();
                        },
                  child: const Text('Accept server version'),
                ),
              ],
            )
          : null,
    );
  }

  Widget pendingRow(Json row) {
    if (row['state'] == 'blocked') {
      return const RecordRow(
        leading: _TypeIcon(Icons.lock_outline),
        title: 'Observation blocked',
        meta: ['Your assignment to this farm was removed.'],
        status: StatusLabel('Farm access removed', tone: Tone.danger),
      );
    }
    final data = jsonDecode(row['data']) as Json;
    final matches = records.where((r) => r['id'] == row['id']);
    final remote = matches.isEmpty
        ? null
        : jsonDecode(matches.first['data']) as Json;
    final conflict = row['state'] == 'conflict';
    final editable =
        [
          'pending',
          'invalid',
          'conflict',
          'upload_failed',
        ].contains(row['state']) &&
        (!conflict || remote?['review_status'] == 'needs_correction');
    final (stateText, tone) = changeLabel(row['state']);
    return RecordRow(
      leading: _TypeIcon(
        row['photo'] != null
            ? Icons.photo_camera_outlined
            : Icons.visibility_outlined,
      ),
      title: '${data['condition']}',
      meta: [
        [
          formatDate(data['observed_on']),
          if (queue) farmName(row['farm']),
        ].where((v) => v.isNotEmpty).join(', '),
        if (!conflict) humanize(row['message']),
      ],
      status: StatusLabel(stateText, tone: tone),
      onTap: busy || !editable
          ? null
          : () => compose(row['farm'], local: row, remote: remote),
      trailing: busy || !editable ? const SizedBox.shrink() : null,
      body: conflict
          ? _ConflictPanel(
              server: remote == null
                  ? null
                  : [
                      'Version ${remote['version']}: ${remote['condition']}',
                      reviewLabel(remote['review_status']).$1,
                      '${remote['notes'] ?? ''}',
                      '${remote['issues'] ?? ''}',
                      '${remote['correction_note'] ?? ''}',
                    ].where((v) => v.trim().isNotEmpty).join('\n'),
              actions: [
                if (editable)
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: busy
                        ? null
                        : () =>
                              compose(row['farm'], local: row, remote: remote),
                    child: const Text('Reapply my edits'),
                  ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await store!.db.delete(
                            'pending',
                            where: 'id=?',
                            whereArgs: [row['id']],
                          );
                          await refresh();
                        },
                  child: const Text('Accept server version'),
                ),
              ],
            )
          : null,
    );
  }

  Widget cropRow(Json data, {String? state, String? message}) {
    final matches = crops.where((row) => row['id'] == data['id']);
    final latest = matches.isEmpty
        ? null
        : jsonDecode(matches.first['data']) as Json;
    final enumerator = store!.role == 'Field Enumerator';
    final locked = state == 'blocked' || state == 'retry';
    final (stateText, tone) = changeLabel(state);
    return RecordRow(
      leading: const _TypeIcon(Icons.grass_outlined),
      title: '${data['crop_type']}, ${data['variety']}',
      meta: [
        'Planted ${formatDate(data['planting_date'])}',
        'Harvest expected ${formatDate(data['expected_harvest_date'])}',
        if (message != null && message.isNotEmpty) humanize(message),
      ],
      status: state == null ? null : StatusLabel(stateText, tone: tone),
      body: state == 'conflict' && latest != null
          ? _ConflictPanel(
              server:
                  '${latest['crop_type']}, ${latest['variety']}\n${formatDate(latest['planting_date'])} to ${formatDate(latest['expected_harvest_date'])}',
              note: 'Tap the record to review and reapply your changes.',
            )
          : null,
      trailing: enumerator && !busy && !locked
          ? const _EditHint()
          : const SizedBox.shrink(),
      onTap: busy || !enumerator || locked
          ? null
          : () => editCrop(
              data: state == 'conflict' && latest != null
                  ? {...data, 'version': latest['version']}
                  : data,
            ),
    );
  }

  bool canCorrectObservation(Json data) =>
      store!.role == 'Field Enumerator' &&
      data['review_status'] == 'needs_correction' &&
      data['author_id'] == store!.account;

  Widget recordRow(Json data) {
    final canEdit = canCorrectObservation(data);
    final (review, tone) = reviewLabel(data['review_status']);
    return RecordRow(
      leading: _TypeIcon(
        data['has_photo'] == true
            ? Icons.photo_camera_outlined
            : Icons.visibility_outlined,
      ),
      title: '${data['condition']}',
      meta: [
        formatDate(data['observed_on']),
        if ((data['issues'] ?? '') != '') 'Issues: ${data['issues']}',
        '${data['notes'] ?? ''}',
      ],
      status: StatusLabel(review, tone: tone),
      body: (data['correction_note'] ?? '') != ''
          ? Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Notice(
                'Reviewer: ${data['correction_note']}',
                tone: Tone.danger,
                icon: Icons.rate_review_outlined,
              ),
            )
          : null,
      onTap: busy ? null : () => openObservation(data, canEdit: canEdit),
    );
  }

  Future<void> openObservation(Json data, {required bool canEdit}) async {
    final farmId = farm!['id'];
    final cropId = data['crop_record'];
    final crop = crops
        .where((c) => c['id'] == cropId)
        .map((c) => jsonDecode(c['data']) as Json)
        .firstOrNull;
    final key = '${data['id']}@${data['version']}';
    final (review, tone) = reviewLabel(data['review_status']);
    final edit = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ObservationDetail(
          data: data,
          status: StatusLabel(review, tone: tone),
          cropLabel: crop == null
              ? null
              : '${crop['crop_type']}, ${crop['variety']}',
          canEdit: canEdit,
          loadPhoto: data['has_photo'] == true
              ? () async {
                  final cached = photos[key];
                  if (cached != null) return cached;
                  final bytes = await (widget.photoWith ?? store!.photo)(
                    farmId,
                    data['id'],
                  );
                  photos[key] = bytes;
                  return bytes;
                }
              : null,
        ),
      ),
    );
    if (edit == true && mounted && farm?['id'] == farmId) {
      await compose(farmId, remote: data);
    }
  }

  // --------------------------------------------------------------- shell

  int get waiting => pending.length + changes.length;

  int get attention =>
      pending.where((p) => attentionStates.contains(p['state'])).length +
      changes.where((c) => attentionStates.contains(c['state'])).length;

  String farmName(Object? id) {
    final match = farms.where((f) => f['id'] == id);
    return match.isEmpty ? '' : '${match.first['name']}';
  }

  Json farmData(Json f) => f['data'] == null
      ? {'id': f['id'], 'name': f['name']}
      : jsonDecode(f['data']) as Json;

  void openFarm(Json f) => setState(() {
    farm = f;
    queue = false;
    farmTab = store!.role == 'Farm Operator' ? 2 : 1;
  });

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        backgroundColor: LinangColors.forest,
        body: Center(child: LinangMark(size: 64, reverse: true)),
      );
    }
    if (store == null) {
      return SignInScreen(
        username: username,
        password: password,
        busy: busy,
        error: status,
        onSubmit: login,
      );
    }
    final Widget page;
    final Widget? action;
    if (queue) {
      page = outbox();
      action = null;
    } else if (farm == null) {
      page = farmList();
      action = store!.role == 'Field Enumerator'
          ? _PrimaryAction(
              label: 'Register farm',
              icon: Icons.add_location_alt_outlined,
              onPressed: busy ? null : () => addFarm(),
            )
          : null;
    } else {
      page = farmDetail();
      action = farmAction();
    }
    return PopScope(
      canPop: !queue && farm == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (farm != null) {
            farm = null;
          } else {
            queue = false;
          }
        });
      },
      child: Scaffold(
        body: AnimatedSwitcher(
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          child: KeyedSubtree(
            key: ValueKey('${queue}_${farm?['id']}'),
            child: page,
          ),
        ),
        floatingActionButton: action,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        bottomNavigationBar: NavigationBar(
          selectedIndex: queue ? 1 : 0,
          onDestinationSelected: (i) => setState(() {
            queue = i == 1;
            if (!queue) farm = null;
          }),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.landscape_outlined),
              selectedIcon: Icon(Icons.landscape),
              label: 'Farms',
            ),
            NavigationDestination(
              icon: Badge(
                label: Text('$waiting'),
                isLabelVisible: waiting > 0,
                backgroundColor: LinangColors.harvest,
                textColor: LinangColors.forest900,
                child: const Icon(Icons.outbox_outlined),
              ),
              selectedIcon: Badge(
                label: Text('$waiting'),
                isLabelVisible: waiting > 0,
                backgroundColor: LinangColors.harvest,
                textColor: LinangColors.forest900,
                child: const Icon(Icons.outbox),
              ),
              label: 'Outbox',
              tooltip: waiting > 0
                  ? 'Outbox, ${plural(waiting, 'change')} waiting'
                  : 'Outbox',
            ),
          ],
        ),
      ),
    );
  }

  Widget syncStrip() => _SyncStrip(
    phase: phase,
    message: status,
    waiting: waiting,
    attention: attention,
    lastSynced: lastSynced,
    onSync: busy ? null : sync,
    onSignOut: busy ? null : showAccount,
  );

  Widget accountButton() => IconButton(
    tooltip: 'Account and sign out',
    onPressed: busy ? null : showAccount,
    icon: CircleAvatar(
      radius: 15,
      backgroundColor: LinangColors.forest700,
      child: Text(
        store!.role == 'Farm Operator' ? 'FO' : 'FE',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  Future<void> showAccount() async {
    final host = Uri.tryParse(store!.origin)?.host ?? store!.origin;
    final signOut = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) {
        final text = Theme.of(context).textTheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(gutter, 0, gutter, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Text('Account', style: text.headlineSmall),
                Surface(
                  children: [
                    _Fact('Role', store!.role),
                    _Fact('Server', host),
                    _Fact(
                      'On this phone',
                      waiting == 0
                          ? 'Everything is synced'
                          : '${plural(waiting, 'change')} not yet synced',
                    ),
                  ],
                ),
                if (waiting > 0)
                  Notice(
                    'Unsynced work stays on this phone. It sends after you sign in again with the same account.',
                    tone: Tone.warning,
                  ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: LinangColors.danger,
                    side: const BorderSide(color: LinangColors.danger),
                  ),
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.logout),
                  label: const Text('Sign out'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (signOut == true) await logout();
  }

  List<Widget> correctionRows() {
    if (store!.role != 'Field Enumerator') return [];
    final farmsById = {for (final f in farms) f['id']: f};
    final pendingById = {for (final row in pending) row['id']: row};
    final rows = <Widget>[];
    for (final row in records) {
      final targetFarm = farmsById[row['farm']];
      final draft = pendingById[row['id']];
      if (targetFarm == null ||
          const {'pending', 'retry', 'blocked', 'restricted'}
              .contains(draft?['state'])) {
        continue;
      }
      final data = jsonDecode(row['data']) as Json;
      if (!canCorrectObservation(data)) continue;
      final note = '${data['correction_note'] ?? ''}'.trim();
      rows.add(
        RecordRow(
          leading: const _TypeIcon(Icons.rate_review_outlined),
          title: '${data['condition']}',
          meta: ['${targetFarm['name']}', formatDate(data['observed_on'])],
          body: note.isEmpty
              ? null
              : Text(
                  'Reviewer: $note',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: LinangColors.danger,
                  ),
                ),
          onTap: () async {
            openFarm(targetFarm);
            if (busy) return;
            if (draft == null) {
              await openObservation(data, canEdit: true);
            } else {
              await compose(row['farm'], local: draft, remote: data);
            }
          },
        ),
      );
    }
    return rows;
  }

  Widget farmList() {
    final text = Theme.of(context).textTheme;
    final enumerator = store!.role == 'Field Enumerator';
    final corrections = correctionRows();
    final today = DateTime.now();
    final rows = farmsByDistance(
      farms,
      position: devicePosition,
      coordinatesOf: (f) => farmCoordinates(farmData(f)),
      nameOf: (f) => f['name'] as String,
    );
    final due = <Object?>{};
    final harvest = <Object?, int>{};
    final localCrops = changes.where((c) => c['kind'] == 'crop').toList();
    final localCropIds = localCrops.map((c) => c['id']).toSet();
    final effectiveCrops = [
      ...crops.where((c) => !localCropIds.contains(c['id'])),
      ...localCrops,
    ];
    final observations = [...records, ...pending];
    for (final f in farms) {
      final id = f['id'];
      if (enumerator &&
          isVisitDue(
            observations
                .where((r) => r['farm'] == id)
                .map((r) => jsonDecode(r['data'])['observed_on']),
            today,
          )) {
        due.add(id);
      }
      final days = daysUntilHarvest(
        effectiveCrops
            .where((c) => c['farm'] == id)
            .map((c) => jsonDecode(c['data'])['expected_harvest_date']),
        today,
      );
      if (days != null) harvest[id] = days;
    }
    final summary = [
      if (due.isNotEmpty) '${due.length} due for a visit',
      if (harvest.isNotEmpty) '${harvest.length} harvest soon',
    ].join(', ');
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: ForestHead(
            title: 'Your farms',
            subtitle: farms.isEmpty
                ? store!.role
                : '${store!.role}, ${plural(farms.length, 'assigned farm')}',
            extra: summary.isEmpty
                ? null
                : Text(
                    summary,
                    style: text.bodyMedium?.copyWith(
                      color: LinangColors.forest100,
                    ),
                  ),
            actions: [accountButton()],
            bottom: syncStrip(),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(gutter, 20, gutter, 110),
          sliver: SliverList.list(
            children: [
              if (corrections.isNotEmpty) ...[
                SectionHead('Returned for correction (${corrections.length})'),
                Surface(children: corrections),
                const SizedBox(height: 20),
              ],
              if (farms.isEmpty)
                EmptyNote(
                  title: 'No farms yet',
                  body: enumerator
                      ? 'Register the first farm you visit. It is saved on this phone and synced when you have signal.'
                      : 'Farms appear here once an administrator assigns them to you and the phone syncs.',
                )
              else
                Surface(
                  children: [
                    for (final row in rows)
                      farmRow(
                        row.farm,
                        distance: row.distance,
                        due: due.contains(row.farm['id']),
                        harvestDays: harvest[row.farm['id']],
                      ),
                  ],
                ),
              if (farms.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                  child: Text(
                    'A gold point on a farm means it has work saved on this phone that hasn\'t synced yet.',
                    style: text.bodySmall?.copyWith(
                      color: LinangColors.inkMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget farmRow(
    Json f, {
    required double? distance,
    required bool due,
    required int? harvestDays,
  }) {
    final id = f['id'];
    final data = farmData(f);
    final cropCount =
        crops.where((c) => c['farm'] == id).length +
        changes
            .where(
              (c) =>
                  c['farm'] == id &&
                  c['kind'] == 'crop' &&
                  !crops.any((r) => r['id'] == c['id']),
            )
            .length;
    final obsCount =
        records.where((r) => r['farm'] == id).length +
        pending
            .where(
              (p) => p['farm'] == id && !records.any((r) => r['id'] == p['id']),
            )
            .length;
    final mine = [
      ...pending.where((p) => p['farm'] == id),
      ...changes.where((c) => c['farm'] == id),
    ];
    final local = mine.length;
    final urgent = mine
        .where((r) => attentionStates.contains(r['state']))
        .length;
    final isNew = changes.any(
      (c) =>
          c['id'] == id &&
          c['kind'] == 'farm' &&
          !(jsonDecode(c['data'])['_edit'] == true),
    );
    final area = data['area'];
    return RecordRow(
      leading: FarmGlyph(waiting: local > 0),
      title: '${f['name']}',
      meta: [
        [
          if (area != null && '$area' != '') '$area ha',
          plural(cropCount, 'crop'),
          plural(obsCount, 'observation'),
          if (distance != null) formatDistance(distance),
        ].join(', '),
        if (store!.role == 'Farm Operator' && data['enumerator_name'] != null)
          'Enumerator: ${data['enumerator_name']}'
        else if (store!.role != 'Farm Operator' &&
            data.containsKey('operator_name'))
          'Operator: ${data['operator_name'] ?? 'not assigned yet'}',
      ],
      body: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          ?(isNew
              ? const StatusLabel('New, not yet on the server', tone: Tone.info)
              : urgent > 0
              ? StatusLabel(
                  urgent == 1
                      ? '1 needs your attention'
                      : '$urgent need your attention',
                  tone: Tone.warning,
                )
              : local > 0
              ? StatusLabel(
                  '${plural(local, 'change')} waiting to sync',
                  tone: Tone.info,
                )
              : null),
          if (due) const StatusLabel('Due for a visit', tone: Tone.warning),
          if (harvestDays != null)
            StatusLabel(
              harvestDays == 0
                  ? 'Harvest today'
                  : 'Harvest in ${plural(harvestDays, 'day')}',
              tone: Tone.success,
            ),
        ],
      ),
      onTap: () => openFarm(f),
    );
  }

  Widget? farmAction() {
    final enumerator = store!.role == 'Field Enumerator';
    final operator = store!.role == 'Farm Operator';
    return switch (farmTab) {
      0 when enumerator => _PrimaryAction(
        label: 'Add crop record',
        icon: Icons.add,
        onPressed: busy ? null : () => editCrop(),
      ),
      1 when enumerator => _PrimaryAction(
        label: 'Record observation',
        icon: Icons.add_a_photo_outlined,
        onPressed: busy ? null : () => compose(farm!['id']),
      ),
      2 when operator => _PrimaryAction(
        label: 'Log activity',
        icon: Icons.add,
        onPressed: busy ? null : () => editActivity(),
      ),
      _ => null,
    };
  }

  Future<void> openFarmInMaps(Coordinates coordinates, String name) async {
    final point = '${coordinates.latitude},${coordinates.longitude}';
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final label = Uri.encodeComponent(name)
          .replaceAll('(', '%28')
          .replaceAll(')', '%29');
      final geo = Uri.parse('geo:$point?q=$point($label)');
      try {
        if (await launchUrl(geo, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Try the HTTPS link when there is no working geo handler.
      }
    }
    final maps = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=$point',
    );
    try {
      if (await launchUrl(maps, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Report launch failures the same way as an unavailable handler.
    }
    notify('Could not open Maps.');
  }

  Widget farmDetail() {
    final id = farm!['id'];
    final data = farmData(farm!);
    final enumerator = store!.role == 'Field Enumerator';
    final items = pending.where((r) => r['farm'] == id).toList();
    final saved = records
        .where((r) => r['farm'] == id && !items.any((p) => p['id'] == r['id']))
        .toList();
    final serverCrops = crops
        .where(
          (r) => r['farm'] == id && !changes.any((c) => c['id'] == r['id']),
        )
        .toList();
    final localCrops = changes
        .where((r) => r['farm'] == id && r['kind'] == 'crop')
        .toList();
    final serverActivities = activities
        .where(
          (r) => r['farm'] == id && !changes.any((c) => c['id'] == r['id']),
        )
        .toList();
    final localActivities = changes
        .where((r) => r['farm'] == id && r['kind'] == 'activity')
        .toList();
    final counts = [
      serverCrops.length + localCrops.length,
      items.length + saved.length,
      serverActivities.length + localActivities.length,
    ];
    final coordinates = farmCoordinates(data);
    final lat = coordinates?.latitude;
    final lng = coordinates?.longitude;
    final List<Widget> rows;
    final Widget empty;
    switch (farmTab) {
      case 0:
        rows = [
          for (final row in serverCrops) cropRow(jsonDecode(row['data'])),
          for (final row in localCrops)
            cropRow(
              jsonDecode(row['data']),
              state: row['state'],
              message: row['message'],
            ),
        ];
        empty = EmptyNote(
          title: 'No crop records',
          body: enumerator
              ? 'Add what is planted here, with planting and expected harvest dates.'
              : 'The field enumerator adds crop records for this farm.',
        );
      case 1:
        rows = [
          ...items.map(pendingRow),
          for (final row in saved) recordRow(jsonDecode(row['data'])),
        ];
        empty = EmptyNote(
          title: 'No observations yet',
          body: enumerator
              ? 'Record what you see on each visit: crop condition, issues and a photo.'
              : 'Observations recorded by the field enumerator appear here.',
        );
      default:
        final queuedActivities = localActivities.where(
          (row) => const {'pending', 'retry'}.contains(row['state']),
        );
        final queuedActivityIds = queuedActivities.map((row) => row['id']).toSet();
        final harvestTotals = harvestTotalsByCrop([
          for (final row in activities)
            if (row['farm'] == id && !queuedActivityIds.contains(row['id']))
              jsonDecode(row['data']) as Json,
          for (final row in queuedActivities) jsonDecode(row['data']) as Json,
        ]);
        Widget buildActivity(Json row, {bool local = false}) {
          final activity = jsonDecode(row['data']) as Json;
          return activityRow(
            activity,
            local: local ? row : null,
            cropHarvest: activity['activity_type'] == 'harvest'
                ? harvestTotals[activity['crop_record']]
                : null,
            farmArea: data['area'],
          );
        }

        rows = [
          ...serverActivities.map(buildActivity),
          for (final row in localActivities) buildActivity(row, local: true),
        ];
        empty = EmptyNote(
          title: 'No field activities',
          body: store!.role == 'Farm Operator'
              ? 'Log land preparation, planting, fertilization, irrigation and harvests as you do them.'
              : 'The farm operator logs activities and harvests here.',
        );
    }
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: ForestHead(
            leading: IconButton(
              tooltip: 'Back to farms',
              color: Colors.white,
              onPressed: () => setState(() => farm = null),
              icon: const BackButtonIcon(),
            ),
            compact: true,
            title: '${farm!['name']}',
            subtitle: [
              if ((data['area'] ?? '') != '') '${data['area']} hectares',
              if (lat != null && lng != null)
                '${lat.abs().toStringAsFixed(4)}° ${lat >= 0 ? 'N' : 'S'}, ${lng.abs().toStringAsFixed(4)}° ${lng >= 0 ? 'E' : 'W'}',
            ].join('\n'),
            extra: data.containsKey('operator_name')
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _Person(
                          role: 'Operator',
                          name: data['operator_name'] ?? 'Not assigned yet',
                          missing: data['operator_name'] == null,
                        ),
                        if (data['enumerator_name'] != null)
                          _Person(
                            role: 'Enumerator',
                            name: data['enumerator_name'],
                          ),
                      ],
                    ),
                  )
                : null,
            actions: [
              if (coordinates != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () =>
                      openFarmInMaps(coordinates, '${farm!['name']}'),
                  icon: const Icon(Icons.map_outlined, size: 20),
                  label: const Text('Open in Maps'),
                ),
              if (enumerator)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: busy ? null : () => addFarm(current: data),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  label: const Text('Edit farm'),
                ),
            ],
            bottom: syncStrip(),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(gutter, 16, gutter, 110),
          sliver: SliverList.list(
            children: [
              _Segmented(
                labels: const ['Crops', 'Observations', 'Activities'],
                counts: counts,
                selected: farmTab,
                onChanged: (i) => setState(() => farmTab = i),
              ),
              const SizedBox(height: 16),
              if (rows.isEmpty) empty else Surface(children: rows),
            ],
          ),
        ),
      ],
    );
  }

  Widget outbox() {
    const attention = attentionStates;
    final changeRows = [
      for (final change in changes)
        (change, attention.contains(change['state'])),
    ];
    final pendingRows = [
      for (final row in pending) (row, attention.contains(row['state'])),
    ];
    List<Widget> section(bool urgent) => [
      for (final (c, a) in changeRows)
        if (a == urgent) changeRow(c),
      for (final (p, a) in pendingRows)
        if (a == urgent) pendingRow(p),
    ];
    final urgent = section(true), waitingRows = section(false);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: ForestHead(
            title: 'Outbox',
            subtitle: waiting == 0
                ? 'Nothing waiting on this phone'
                : '${plural(waiting, 'change')} saved on this phone',
            actions: [accountButton()],
            bottom: syncStrip(),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(gutter, 20, gutter, 32),
          sliver: SliverList.list(
            children: [
              if (waiting == 0)
                const EmptyNote(
                  title: 'Everything is synced',
                  body: 'Records you save without signal wait here, then send on their own when the phone is back online.',
                ),
              if (urgent.isNotEmpty) ...[
                SectionHead(
                  'Needs your attention',
                  note: 'These won\'t send until you fix or resolve them.',
                ),
                Surface(children: urgent),
                const SizedBox(height: 28),
              ],
              if (waitingRows.isNotEmpty) ...[
                SectionHead(
                  'Waiting to send',
                  note: 'These send on their own when there is a connection.',
                ),
                Surface(children: waitingRows),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget changeRow(Json change) {
    final data = jsonDecode(change['data']) as Json;
    final kind = change['kind'];
    final (stateText, tone) = changeLabel(change['state']);
    final title = switch (kind) {
      'farm' => 'Farm: ${data['name'] ?? ''}',
      'activity' =>
        'Activity: ${activityTypes[data['activity_type']] ?? data['activity_type']}',
      _ => 'Crop record: ${data['crop_type'] ?? ''}',
    };
    final opensFarm = kind != 'farm' && change['state'] != 'blocked';
    return RecordRow(
      leading: _TypeIcon(switch (kind) {
        'farm' => Icons.landscape_outlined,
        'activity' => activityIcons[data['activity_type']],
        _ => Icons.grass_outlined,
      }),
      title: title,
      meta: [
        if (kind != 'farm') farmName(change['farm']),
        humanize(change['message']),
      ],
      status: StatusLabel(stateText, tone: tone),
      onTap: opensFarm
          ? () {
              final matches = farms.where((f) => f['id'] == change['farm']);
              if (matches.isNotEmpty) {
                openFarm(matches.first);
                setState(() => farmTab = kind == 'activity' ? 2 : 0);
              }
            }
          : null,
      trailing: opensFarm ? null : const SizedBox.shrink(),
    );
  }
}

// ------------------------------------------------------------- labels

const attentionStates = {
  'invalid',
  'conflict',
  'blocked',
  'upload_failed',
  'restricted',
};

/// Server messages name fields by their API keys ("expected_harvest_date: …").
/// Show them the way the forms label them.
String humanize(Object? message) =>
    '${message ?? ''}'.replaceAllMapped(RegExp(r'(^|\n)([a-z_]+): '), (m) {
      final words = m[2]!.replaceAll('_', ' ');
      return '${m[1]}${words[0].toUpperCase()}${words.substring(1)}: ';
    });

(String, Tone) changeLabel(Object? state) => switch (state) {
  'pending' => ('Waiting to sync', Tone.info),
  'retry' => ('Sync interrupted, will retry', Tone.warning),
  'invalid' => ('Needs a fix', Tone.danger),
  'conflict' => ('Changed on the server', Tone.warning),
  'blocked' => ('Farm access removed', Tone.danger),
  'upload_failed' => ('Photo not sent yet', Tone.warning),
  'restricted' => ('Not allowed', Tone.danger),
  _ => ('${state ?? ''}', Tone.neutral),
};

(String, Tone) reviewLabel(Object? status) => switch (status) {
  'pending_review' => ('Pending review', Tone.info),
  'approved' => ('Approved', Tone.success),
  'needs_correction' => ('Needs correction', Tone.danger),
  _ => ('${status ?? 'Unreviewed'}', Tone.neutral),
};

String unitLabel(Object? unit) => unit == 'sacks' ? 'sacks' : 'kg';

String _quantity(Object? value) {
  final n = double.tryParse('$value');
  if (n == null) return '${value ?? ''}';
  return n == n.roundToDouble() ? n.toStringAsFixed(0) : '$n';
}

// ------------------------------------------------------- private parts

class _TypeIcon extends StatelessWidget {
  const _TypeIcon(this.icon);
  final IconData? icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: LinangColors.paper,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: LinangColors.line),
      ),
      child: Icon(
        icon ?? Icons.circle_outlined,
        size: 21,
        color: LinangColors.forest700,
      ),
    ),
  );
}

class _EditHint extends StatelessWidget {
  const _EditHint();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: 2),
    child: Icon(
      Icons.edit_outlined,
      size: 20,
      color: LinangColors.forest700,
      semanticLabel: 'Edit',
    ),
  );
}

class _ConflictPanel extends StatelessWidget {
  const _ConflictPanel({this.server, this.note, this.actions = const []});
  final String? server;
  final String? note;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: LinangColors.paper,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: LinangColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        const Text(
          'On the server now',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: LinangColors.warning,
          ),
        ),
        if (server != null)
          Text(server!, style: const TextStyle(height: 1.4, fontSize: 14.5)),
        if (note != null)
          Text(
            note!,
            style: const TextStyle(color: LinangColors.inkMuted, fontSize: 13),
          ),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ],
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(
            label,
            style: const TextStyle(color: LinangColors.inkMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: gutter),
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E0E2A1F),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    ),
  );
}

/// Switches between the three record types of one farm. The selected segment
/// is the one thing that floats, as on the web.
class _Segmented extends StatelessWidget {
  const _Segmented({
    required this.labels,
    required this.counts,
    required this.selected,
    required this.onChanged,
  });
  final List<String> labels;
  final List<int> counts;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: LinangColors.paper200,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: i == selected,
              button: true,
              label: '${labels[i]}, ${counts[i]}',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: i == selected
                        ? const [
                            BoxShadow(
                              color: Color(0x1A163C2D),
                              blurRadius: 6,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '${counts[i]}',
                        style: TextStyle(
                          fontFamily: linangDisplayFont,
                          fontWeight: FontWeight.w600,
                          fontSize: 17,
                          height: 1.1,
                          color: i == selected
                              ? LinangColors.forest
                              : LinangColors.inkMuted,
                        ),
                      ),
                      Text(
                        labels[i],
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: i == selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: i == selected
                              ? LinangColors.forest
                              : LinangColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// The sync line under every page head: what the phone is doing with your
/// records right now, in plain words, and a way to sync on demand.
class _SyncStrip extends StatelessWidget {
  const _SyncStrip({
    required this.phase,
    required this.message,
    required this.waiting,
    required this.attention,
    required this.lastSynced,
    required this.onSync,
    required this.onSignOut,
  });
  final VoidCallback? onSignOut;
  final SyncPhase phase;
  final String message;
  final int waiting;
  final int attention;
  final DateTime? lastSynced;
  final VoidCallback? onSync;

  @override
  Widget build(BuildContext context) {
    final waitingNote = waiting > 0
        ? '${plural(waiting, 'change')} saved on this phone.'
        : 'Your work is saved on this phone.';
    final (
      IconData icon,
      Color color,
      String title,
      String detail,
    ) = switch (phase) {
      SyncPhase.syncing => (
        Icons.sync,
        LinangColors.harvest,
        'Syncing',
        waiting > 0
            ? 'Sending ${plural(waiting, 'change')}…'
            : 'Checking for updates…',
      ),
      SyncPhase.synced when attention > 0 => (
        Icons.report_gmailerrorred,
        LinangColors.harvest,
        'Synced, with ${attention == 1 ? '1 item' : '$attention items'} to check',
        'Open the outbox to fix or resolve ${attention == 1 ? 'it' : 'them'}.',
      ),
      SyncPhase.synced => (
        Icons.cloud_done_outlined,
        const Color(0xffa9d18e),
        'Up to date',
        '',
      ),
      SyncPhase.offline => (
        Icons.cloud_off_outlined,
        LinangColors.harvest,
        'Offline',
        waitingNote,
      ),
      SyncPhase.unreachable => (
        Icons.cloud_off_outlined,
        LinangColors.harvest,
        'Server not reachable',
        '$waitingNote Retrying in 30 seconds.',
      ),
      SyncPhase.expired => (
        Icons.lock_clock_outlined,
        const Color(0xffffb4a8),
        'Session expired',
        'Sign out, then sign in again with the same account.',
      ),
      SyncPhase.failed => (
        Icons.error_outline,
        const Color(0xffffb4a8),
        'Sync stopped',
        message,
      ),
      SyncPhase.idle => (
        Icons.cloud_queue,
        LinangColors.forest100,
        lastSynced == null ? 'Not synced yet' : 'Ready to sync',
        waitingNote,
      ),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        color: LinangColors.forest900,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(gutter, 8, 8, 8),
              child: Row(
                spacing: 12,
                children: [
                  Icon(icon, color: color, size: 22),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$title\n',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                            ),
                          ),
                          TextSpan(
                            text: [
                              if (lastSynced case final time?)
                                formatLastSynced(time, DateTime.now()),
                              if (detail.isNotEmpty) detail,
                            ].join('\n'),
                            style: const TextStyle(
                              color: LinangColors.forest100,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                      style: const TextStyle(height: 1.35),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: LinangColors.harvest,
                      disabledForegroundColor: LinangColors.forest100
                          .withValues(alpha: .5),
                    ),
                    onPressed: phase == SyncPhase.expired ? onSignOut : onSync,
                    child: Text(
                      phase == SyncPhase.expired ? 'Sign out' : 'Sync now',
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 3,
              child: phase == SyncPhase.syncing
                  ? const LinearProgressIndicator(minHeight: 3)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _Person extends StatelessWidget {
  const _Person({required this.role, required this.name, this.missing = false});
  final String role;
  final String name;
  final bool missing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
    decoration: BoxDecoration(
      color: LinangColors.forest700,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$role  ',
            style: const TextStyle(color: LinangColors.forest100),
          ),
          TextSpan(
            text: name,
            style: TextStyle(
              color: missing ? LinangColors.harvest : Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      style: const TextStyle(fontSize: 13.5),
    ),
  );
}
