import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'field_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FieldApp());
}

const server = String.fromEnvironment(
  'API_ORIGIN',
  defaultValue: 'https://satisfactory-flo-inarguably.ngrok-free.dev',
);

class FieldApp extends StatelessWidget {
  const FieldApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Farm notebook',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff285846)),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: const Notebook(),
  );
}

class Notebook extends StatefulWidget {
  const Notebook({super.key});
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
  Json? farm;
  List<Json> farms = [], records = [], pending = [], crops = [], changes = [];
  List<Json> activities = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    initialize();
  }

  Future<void> initialize() async {
    try {
      store = await FieldStore.restore();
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
    if (state == AppLifecycleState.resumed) sync();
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
  }

  Future<void> login() async {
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
      password.clear();
      await refresh();
    } catch (e) {
      status = 'Sign-in failed. $e';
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
      records = [];
      pending = [];
      busy = false;
      status = '';
    });
  }

  Future<void> sync() async {
    final s = store;
    if (s == null || busy || editing) return;
    retry?.cancel();
    final networks = await Connectivity().checkConnectivity();
    if (!mounted || store != s || busy || editing) return;
    if (networks.contains(ConnectivityResult.none)) {
      setState(() => status = 'Offline. Work saved on this device.');
      return;
    }
    setState(() {
      busy = true;
      status = 'Syncing…';
    });
    try {
      await s.sync();
      status = 'Up to date';
    } on ApiFailure catch (e) {
      status = e.status == 401
          ? 'Session expired. Sign out and sign in again with the same account.'
          : e.toString();
      if (e.status >= 500) {
        scheduleRetry();
      }
    } catch (e) {
      status = 'Offline or server unavailable. Work saved on this device.';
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
        if (mounted) {
          setState(() => status = 'Sync the farm before editing it.');
        }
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
        'data': jsonEncode(data),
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
    }
    editing = false;
    await sync();
  }

  Widget activityRow(Json data, {Json? local}) {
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
    return Column(
      children: [
        ListTile(
          title: Text(label),
          subtitle: Text(
            [
              data['performed_on'],
              if (data['activity_type'] == 'harvest')
                '${data['quantity']} ${data['unit']}',
              ?state,
              ?local?['message'],
              if (state == 'conflict' && latest != null)
                'Server: ${activityTypes[latest['activity_type']]} · ${latest['performed_on']} · ${latest['quantity'] ?? ''} ${latest['unit'] ?? ''}',
            ].where((v) => v != null && v != '').join('\n'),
          ),
          trailing: canEdit ? const Icon(Icons.edit_outlined) : null,
          onTap: canEdit
              ? () => editActivity(
                  data: data,
                  local: local,
                  latest: state == 'conflict' ? latest : null,
                )
              : null,
        ),
        if (state == 'conflict')
          TextButton(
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
    );
  }

  Widget pendingRow(Json row) {
    if (row['state'] == 'blocked') {
      return const ListTile(
        leading: Icon(Icons.lock_outline),
        title: Text('Blocked'),
        subtitle: Text('Farm assignment removed.'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: Text(data['condition']),
          subtitle: Text(
            [
              row['state'],
              row['message'],
              if (conflict && remote != null)
                'Latest server version ${remote['version']}: ${remote['condition']} · ${remote['review_status']}\n${remote['notes'] ?? ''} ${remote['issues'] ?? ''}\n${remote['correction_note'] ?? ''}',
            ].where((x) => x != '').join('\n'),
          ),
          onTap: busy || !editable
              ? null
              : () => compose(row['farm'], local: row, remote: remote),
        ),
        if (conflict)
          TextButton(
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
        if (conflict && editable)
          TextButton(
            onPressed: busy
                ? null
                : () => compose(row['farm'], local: row, remote: remote),
            child: const Text('Reapply my edits'),
          ),
        const Divider(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (store == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Text(
                      'Farm notebook',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    TextField(
                      controller: username,
                      decoration: const InputDecoration(labelText: 'Username'),
                    ),
                    TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password'),
                    ),
                    if (status.isNotEmpty) Text(status),
                    FilledButton(
                      onPressed: busy ? null : login,
                      child: Text(busy ? 'Signing in…' : 'Sign in'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final title = queue ? 'Sync queue' : farm?['name'] ?? 'Assigned farms';
    final items = queue
        ? pending
        : pending.where((r) => r['farm'] == farm?['id']).toList();
    final saved = records.where(
      (r) => r['farm'] == farm?['id'] && !items.any((p) => p['id'] == r['id']),
    );
    return Scaffold(
      appBar: AppBar(
        leading: !queue && farm != null
            ? BackButton(onPressed: () => setState(() => farm = null))
            : null,
        title: const Text('Farm notebook'),
        actions: [
          IconButton(
            tooltip: 'Sync now',
            onPressed: busy ? null : sync,
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: busy ? null : logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 84),
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineMedium),
          Text(status),
          const SizedBox(height: 16),
          if (queue) ...[
            if (items.isEmpty && changes.isEmpty)
              const Text('No pending changes.'),
            for (final change in changes)
              ListTile(
                title: Text(
                  change['kind'] == 'farm'
                      ? 'Farm'
                      : change['kind'] == 'activity'
                      ? 'Field activity'
                      : 'Crop record',
                ),
                subtitle: Text('${change['state']} ${change['message']}'),
                onTap:
                    change['kind'] == 'activity' && change['state'] != 'blocked'
                    ? () {
                        final matches = farms.where(
                          (f) => f['id'] == change['farm'],
                        );
                        if (matches.isNotEmpty) {
                          setState(() {
                            farm = matches.first;
                            queue = false;
                          });
                        }
                      }
                    : null,
              ),
            ...items.map(pendingRow),
          ] else if (farm == null) ...[
            if (farms.isEmpty) const Text('No assigned farms available.'),
            for (final f in farms)
              ListTile(
                leading: const Icon(Icons.agriculture_outlined),
                title: Text(f['name']),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => farm = f),
              ),
          ] else ...[
            if (store!.role == 'Field Enumerator')
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy
                      ? null
                      : () => addFarm(
                          current: farm!['data'] == null
                              ? {'id': farm!['id'], 'name': farm!['name']}
                              : jsonDecode(farm!['data']),
                        ),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit farm'),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Crop records',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (store!.role == 'Field Enumerator')
                  TextButton.icon(
                    onPressed: busy ? null : () => editCrop(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add crop'),
                  ),
              ],
            ),
            for (final row in crops.where(
              (r) =>
                  r['farm'] == farm!['id'] &&
                  !changes.any((c) => c['id'] == r['id']),
            ))
              cropRow(jsonDecode(row['data'])),
            for (final row in changes.where(
              (r) => r['farm'] == farm!['id'] && r['kind'] == 'crop',
            ))
              cropRow(
                jsonDecode(row['data']),
                state: row['state'],
                message: row['message'],
              ),
            const SizedBox(height: 24),
            Text(
              'Field observations',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (items.isEmpty && saved.isEmpty)
              const Text('No observations recorded yet.'),
            ...items.map(pendingRow),
            for (final row in saved) recordRow(jsonDecode(row['data'])),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Field activities',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (store!.role == 'Farm Operator')
                  TextButton.icon(
                    onPressed: busy ? null : () => editActivity(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add activity'),
                  ),
              ],
            ),
            for (final row in activities.where(
              (r) =>
                  r['farm'] == farm!['id'] &&
                  !changes.any((c) => c['id'] == r['id']),
            ))
              activityRow(jsonDecode(row['data'])),
            for (final row in changes.where(
              (r) => r['farm'] == farm!['id'] && r['kind'] == 'activity',
            ))
              activityRow(jsonDecode(row['data']), local: row),
          ],
        ],
      ),
      floatingActionButton: !queue && store!.role == 'Field Enumerator'
          ? FloatingActionButton.extended(
              onPressed: busy
                  ? null
                  : farm == null
                  ? () => addFarm()
                  : () => compose(farm!['id']),
              icon: const Icon(Icons.add),
              label: Text(farm == null ? 'Register farm' : 'Observation'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: queue ? 1 : 0,
        onDestinationSelected: (i) => setState(() {
          queue = i == 1;
          if (!queue) farm = null;
        }),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Badge(
              label: Text('${pending.length + changes.length}'),
              isLabelVisible: pending.isNotEmpty || changes.isNotEmpty,
              child: const Icon(Icons.sync),
            ),
            label: 'Sync queue',
          ),
        ],
      ),
    );
  }

  Widget cropRow(Json data, {String? state, String? message}) {
    final matches = crops.where((row) => row['id'] == data['id']);
    final latest = matches.isEmpty
        ? null
        : jsonDecode(matches.first['data']) as Json;
    return ListTile(
      title: Text('${data['crop_type']} · ${data['variety']}'),
      subtitle: Text(
        'Planted ${data['planting_date']} · Expected ${data['expected_harvest_date']}${state == null ? '' : ' · $state'}${message == null || message.isEmpty ? '' : '\n$message'}${state == 'conflict' && latest != null ? '\nServer: ${latest['crop_type']} · ${latest['variety']}, ${latest['planting_date']} to ${latest['expected_harvest_date']}. Tap to review and reapply your changes.' : ''}',
      ),
      trailing: store!.role == 'Field Enumerator'
          ? const Icon(Icons.edit_outlined)
          : null,
      onTap:
          busy ||
              store!.role != 'Field Enumerator' ||
              (state == 'blocked' || state == 'retry')
          ? null
          : () => editCrop(
              data: state == 'conflict' && latest != null
                  ? {...data, 'version': latest['version']}
                  : data,
            ),
    );
  }

  Widget recordRow(Json data) {
    final canEdit =
        data['review_status'] == 'needs_correction' &&
        data['author_id'] == store!.account;
    return ListTile(
      title: Text(data['condition']),
      subtitle: Text(
        [
          data['observed_on'],
          {
            'pending_review': 'Pending Review',
            'approved': 'Approved',
            'needs_correction': 'Needs Correction',
          }[data['review_status']],
          data['issues'],
          data['notes'],
          data['correction_note'],
        ].where((x) => x != null && x != '').join('\n'),
      ),
      trailing: canEdit ? const Icon(Icons.edit_outlined) : null,
      onTap: canEdit && !busy ? () => compose(farm!['id'], remote: data) : null,
    );
  }
}

const activityTypes = {
  'land_preparation': 'Land preparation',
  'planting': 'Planting',
  'fertilization': 'Fertilization',
  'irrigation': 'Irrigation',
  'harvest': 'Harvest',
};

class ActivityForm extends StatefulWidget {
  final Json? data;
  final List<Json> crops;
  const ActivityForm({super.key, this.data, required this.crops});

  @override
  State<ActivityForm> createState() => _ActivityFormState();
}

class _ActivityFormState extends State<ActivityForm> {
  final form = GlobalKey<FormState>();
  late String type = widget.data?['activity_type'] ?? 'land_preparation';
  late String date =
      widget.data?['performed_on'] ??
      DateTime.now().toIso8601String().substring(0, 10);
  late String? crop = widget.data?['crop_record'];
  late String unit = widget.data?['unit'] ?? 'kg';
  late final quantity = TextEditingController(
    text: widget.data?['quantity']?.toString(),
  );

  @override
  void dispose() {
    quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.data == null ? 'Add activity' : 'Edit activity'),
    ),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: const InputDecoration(labelText: 'Activity type'),
            items: activityTypes.entries
                .map(
                  (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
                )
                .toList(),
            onChanged: (value) => setState(() => type = value!),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Date'),
            subtitle: Text(date),
            trailing: const Icon(Icons.calendar_today),
            onTap: () async {
              final selected = await showDatePicker(
                context: context,
                initialDate: DateTime.parse(date),
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (selected != null) {
                setState(
                  () => date = selected.toIso8601String().substring(0, 10),
                );
              }
            },
          ),
          if (type == 'harvest') ...[
            DropdownButtonFormField<String>(
              initialValue: widget.crops.any((c) => c['id'] == crop)
                  ? crop
                  : null,
              decoration: const InputDecoration(labelText: 'Crop record'),
              items: widget.crops
                  .map(
                    (c) => DropdownMenuItem<String>(
                      value: c['id'],
                      child: Text(
                        '${c['crop_type']} · ${c['variety']} · ${c['planting_date']}',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) => crop = value,
              validator: (value) =>
                  value == null ? 'Select a crop record.' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Quantity'),
              validator: (value) {
                final parsed = double.tryParse(value ?? '');
                return parsed == null || !parsed.isFinite || parsed <= 0
                    ? 'Enter a positive quantity.'
                    : null;
              },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: unit,
              decoration: const InputDecoration(labelText: 'Unit'),
              items: const [
                DropdownMenuItem(value: 'kg', child: Text('Kilograms')),
                DropdownMenuItem(value: 'sacks', child: Text('Sacks')),
              ],
              onChanged: (value) => unit = value!,
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(context, {
                'activity_type': type,
                'performed_on': date,
                'crop_record': type == 'harvest' ? crop : null,
                'quantity': type == 'harvest' ? quantity.text.trim() : null,
                'unit': type == 'harvest' ? unit : null,
              });
            },
            child: const Text('Save activity'),
          ),
        ],
      ),
    ),
  );
}

class ObservationForm extends StatefulWidget {
  final Json? data;
  final Uint8List? photo;
  final bool hasPhoto;
  final String? error;
  final List<Json> crops;
  const ObservationForm({
    super.key,
    this.data,
    this.photo,
    this.hasPhoto = false,
    this.error,
    this.crops = const [],
  });
  @override
  State<ObservationForm> createState() => _ObservationFormState();
}

class _ObservationFormState extends State<ObservationForm> {
  final key = GlobalKey<FormState>();
  late final fields = {
    for (final name in ['condition', 'issues', 'notes'])
      name: TextEditingController(text: widget.data?[name]),
  };
  late String date =
      widget.data?['observed_on'] ??
      DateTime.now().toIso8601String().substring(0, 10);
  late Uint8List? photo = widget.photo;
  String message = '';
  late String? cropId = widget.data?['crop_record'];
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Field observation')),
    body: Form(
      key: key,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Observation date'),
            subtitle: Text(date),
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.parse(date),
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (d != null) {
                setState(() => date = d.toIso8601String().substring(0, 10));
              }
            },
          ),
          DropdownButtonFormField<String>(
            initialValue: widget.crops.any((c) => c['id'] == cropId)
                ? cropId
                : null,
            decoration: const InputDecoration(
              labelText: 'Crop record (optional)',
            ),
            items: [
              const DropdownMenuItem(value: '', child: Text('No crop record')),
              ...{for (final c in widget.crops) c['id']: c}.values.map(
                (c) => DropdownMenuItem<String>(
                  value: c['id'],
                  child: Text('${c['crop_type']} · ${c['variety']}'),
                ),
              ),
            ],
            onChanged: (value) => setState(() => cropId = value),
          ),
          const SizedBox(height: 16),
          for (final entry in fields.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: TextFormField(
                controller: entry.value,
                maxLines: entry.key == 'notes' ? 3 : 1,
                decoration: InputDecoration(
                  labelText: {
                    'condition': 'Condition',
                    'issues': 'Issues (optional)',
                    'notes': 'Field notes (optional)',
                  }[entry.key],
                ),
                validator: (v) =>
                    entry.key == 'condition' &&
                        (v == null || v.trim().isEmpty || v.trim().length > 160)
                    ? 'Enter a condition of 1 to 160 characters.'
                    : null,
              ),
            ),
          if (photo != null)
            Image.memory(
              photo!,
              height: 180,
              semanticLabel: 'Field photo saved with this observation',
            ),
          OutlinedButton.icon(
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(
              photo != null || widget.hasPhoto ? 'Replace photo' : 'Take photo',
            ),
            onPressed: () async {
              try {
                final f = await ImagePicker().pickImage(
                  source: ImageSource.camera,
                  maxWidth: 1800,
                  imageQuality: 85,
                );
                if (f != null) {
                  final bytes = await f.readAsBytes();
                  if (mounted) setState(() => photo = bytes);
                }
              } catch (e) {
                if (mounted) setState(() => message = 'Camera unavailable. $e');
              }
            },
          ),
          if ((widget.error ?? '').isNotEmpty) Text(widget.error!),
          if (message.isNotEmpty) Text(message),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(context, {
                  'observed_on': date,
                  'crop_record': cropId ?? '',
                  for (final e in fields.entries) e.key: e.value.text.trim(),
                  'photo': photo,
                });
              }
            },
            child: const Text('Save observation'),
          ),
        ],
      ),
    ),
  );
}

class FarmForm extends StatefulWidget {
  final Json? data;
  const FarmForm({super.key, this.data});
  @override
  State<FarmForm> createState() => _FarmFormState();
}

class _FarmFormState extends State<FarmForm> {
  final formKey = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.data?['name']);
  late final area = TextEditingController(
    text: widget.data?['area']?.toString(),
  );
  Position? position;
  String message = '';
  bool locating = false;
  @override
  void dispose() {
    name.dispose();
    area.dispose();
    super.dispose();
  }

  Future<void> locate() async {
    setState(() {
      locating = true;
      message = '';
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Turn on device location.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
          'Location permission denied. Allow location access in device settings.',
        );
      }
      final result = await Geolocator.getCurrentPosition();
      if (mounted) setState(() => position = result);
    } catch (e) {
      if (mounted) setState(() => message = 'Could not capture location. $e');
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.data == null ? 'Register farm' : 'Edit farm'),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Farm name'),
            maxLength: 120,
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a farm name.' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: area,
            decoration: const InputDecoration(labelText: 'Area in hectares'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                ? 'Enter a positive area.'
                : null,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: locating ? null : locate,
            icon: const Icon(Icons.my_location),
            label: Text(
              locating ? 'Capturing location...' : 'Capture location',
            ),
          ),
          if (position == null && widget.data?['latitude'] != null)
            Text(
              'Saved location: ${widget.data!['latitude']}, ${widget.data!['longitude']}',
            ),
          if (position != null)
            Text(
              'Location captured: ${position!.latitude.toStringAsFixed(6)}, ${position!.longitude.toStringAsFixed(6)}',
            ),
          if (message.isNotEmpty) Text(message),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: locating
                ? null
                : () {
                    if (!formKey.currentState!.validate()) return;
                    if (position == null && widget.data?['latitude'] == null) {
                      setState(() => message = 'Capture the farm location.');
                      return;
                    }
                    Navigator.pop(context, {
                      'name': name.text.trim(),
                      'area': area.text,
                      'latitude':
                          position?.latitude.toStringAsFixed(6) ??
                          widget.data!['latitude'].toString(),
                      'longitude':
                          position?.longitude.toStringAsFixed(6) ??
                          widget.data!['longitude'].toString(),
                    });
                  },
            child: const Text('Save farm'),
          ),
        ],
      ),
    ),
  );
}

class CropForm extends StatefulWidget {
  final Json? data;
  const CropForm({super.key, this.data});
  @override
  State<CropForm> createState() => _CropFormState();
}

class _CropFormState extends State<CropForm> {
  final formKey = GlobalKey<FormState>();
  late final type = TextEditingController(text: widget.data?['crop_type']);
  late final variety = TextEditingController(text: widget.data?['variety']);
  late String planting =
      widget.data?['planting_date'] ??
      DateTime.now().toIso8601String().substring(0, 10);
  late String harvest = widget.data?['expected_harvest_date'] ?? planting;
  String message = '';
  @override
  void dispose() {
    type.dispose();
    variety.dispose();
    super.dispose();
  }

  Future<void> pickDate(bool isPlanting) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(isPlanting ? planting : harvest),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (date != null) {
      setState(() {
        if (isPlanting) {
          planting = date.toIso8601String().substring(0, 10);
        } else {
          harvest = date.toIso8601String().substring(0, 10);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.data == null ? 'Add crop record' : 'Edit crop record'),
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextFormField(
            controller: type,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Crop type'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a crop type.' : null,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: variety,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Variety'),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a variety.' : null,
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Planting date'),
            subtitle: Text(planting),
            trailing: const Icon(Icons.calendar_today),
            onTap: () => pickDate(true),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Expected harvest date'),
            subtitle: Text(harvest),
            trailing: const Icon(Icons.calendar_today),
            onTap: () => pickDate(false),
          ),
          if (message.isNotEmpty) Text(message),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              if (harvest.compareTo(planting) < 0) {
                setState(
                  () => message =
                      'Expected harvest must be on or after planting.',
                );
                return;
              }
              Navigator.pop(context, {
                'crop_type': type.text.trim(),
                'variety': variety.text.trim(),
                'planting_date': planting,
                'expected_harvest_date': harvest,
              });
            },
            child: const Text('Save crop record'),
          ),
        ],
      ),
    ),
  );
}
