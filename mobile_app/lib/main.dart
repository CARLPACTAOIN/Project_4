import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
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
  List<Json> farms = [], records = [], pending = [];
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
    if (!mounted || s != store) return;
    setState(() {
      farms = f;
      records = r;
      pending = p;
      if (farm != null && !f.any((x) => x['id'] == farm!['id'])) farm = null;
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
            if (items.isEmpty) const Text('No pending changes.'),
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
            const Text('Field observations'),
            if (items.isEmpty && saved.isEmpty)
              const Text('No observations recorded yet.'),
            ...items.map(pendingRow),
            for (final row in saved) recordRow(jsonDecode(row['data'])),
          ],
        ],
      ),
      floatingActionButton: !queue && farm != null
          ? FloatingActionButton.extended(
              onPressed: busy ? null : () => compose(farm!['id']),
              icon: const Icon(Icons.add),
              label: const Text('Observation'),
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
              label: Text('${pending.length}'),
              isLabelVisible: pending.isNotEmpty,
              child: const Icon(Icons.sync),
            ),
            label: 'Sync queue',
          ),
        ],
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

class ObservationForm extends StatefulWidget {
  final Json? data;
  final Uint8List? photo;
  final bool hasPhoto;
  final String? error;
  const ObservationForm({
    super.key,
    this.data,
    this.photo,
    this.hasPhoto = false,
    this.error,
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
