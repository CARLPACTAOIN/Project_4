// Record forms. Each returns its values with Navigator.pop; the notebook in
// main.dart decides how they are stored and synced.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';

import 'brand.dart';
import 'field_logic.dart';
import 'field_store.dart';
import 'ui.dart';

const activityTypes = {
  'land_preparation': 'Land preparation',
  'planting': 'Planting',
  'fertilization': 'Fertilization',
  'irrigation': 'Irrigation',
  'harvest': 'Harvest',
};

const activityIcons = {
  'land_preparation': Icons.agriculture_outlined,
  'planting': Icons.grass_outlined,
  'fertilization': Icons.science_outlined,
  'irrigation': Icons.water_drop_outlined,
  'harvest': Icons.shopping_basket_outlined,
};

const _offlineNote = 'Saved on this phone first, then synced.';

/// The frame every record form shares: a plain app bar, a scrolling body of
/// sections, and the save action pinned within thumb reach.
class _FormPage extends StatelessWidget {
  const _FormPage({
    required this.title,
    required this.formKey,
    required this.children,
    required this.action,
  });
  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final Widget action;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      leading: const CloseButton(),
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(),
      ),
    ),
    body: Form(
      key: formKey,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(gutter, 24, gutter, 24),
        children: children,
      ),
    ),
    bottomNavigationBar: ActionBar(note: _offlineNote, child: action),
  );
}

String _cropLabel(Json c) =>
    '${c['crop_type']}, ${c['variety']} (planted ${formatDate(c['planting_date'])})';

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
  Widget build(BuildContext context) => _FormPage(
    title: widget.data == null ? 'Log activity' : 'Edit activity',
    formKey: form,
    action: FilledButton(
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
    children: [
      FormSection(
        title: 'What was done',
        children: [
          ChoiceGrid<String>(
            options: {
              for (final e in activityTypes.entries)
                e.key: (e.value, activityIcons[e.key]),
            },
            value: type,
            onChanged: (value) => setState(() => type = value),
          ),
          DateField(
            label: 'Date',
            value: date,
            onChanged: (value) => setState(() => date = value),
          ),
        ],
      ),
      if (type == 'harvest')
        FormSection(
          title: 'Harvest',
          note: 'Weigh or count before the crop leaves the farm.',
          children: [
            if (widget.crops.isEmpty)
              const Notice(
                'Harvests are logged against a crop record. Ask the field enumerator to add one for this farm.',
                tone: Tone.warning,
              ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: widget.crops.any((c) => c['id'] == crop)
                  ? crop
                  : null,
              decoration: const InputDecoration(labelText: 'Crop record'),
              hint: const Text('Choose the crop harvested'),
              items: widget.crops
                  .map(
                    (c) => DropdownMenuItem<String>(
                      value: c['id'],
                      child: Text(
                        _cropLabel(c),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) => crop = value,
              validator: (value) =>
                  value == null ? 'Select a crop record.' : null,
            ),
            TextFormField(
              controller: quantity,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                labelText: 'Quantity',
                suffixText: unit == 'kg' ? 'kg' : 'sacks',
              ),
              validator: (value) {
                final parsed = double.tryParse(value ?? '');
                return parsed == null || !parsed.isFinite || parsed <= 0
                    ? 'Enter a positive quantity.'
                    : null;
              },
            ),
            ChoiceGrid<String>(
              options: const {
                'kg': ('Kilograms', null),
                'sacks': ('Sacks', null),
              },
              value: unit,
              onChanged: (value) => setState(() => unit = value),
            ),
          ],
        ),
    ],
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

const _conditions = [
  'Healthy, growing well',
  'Pest damage',
  'Signs of disease',
  'Water stress',
  'Nutrient deficiency',
  'Heavy weeds',
];

class _ObservationFormState extends State<ObservationForm> {
  final key = GlobalKey<FormState>();
  final conditionKey = GlobalKey<FormFieldState<String>>();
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

  Future<void> takePhoto() async {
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
  }

  @override
  Widget build(BuildContext context) {
    final crops = {for (final c in widget.crops) c['id']: c}.values;
    return _FormPage(
      title: widget.data == null ? 'New observation' : 'Edit observation',
      formKey: key,
      action: FilledButton(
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
      children: [
        if ((widget.error ?? '').isNotEmpty) ...[
          Notice(widget.error!),
          const SizedBox(height: 24),
        ],
        FormSection(
          title: 'Visit',
          children: [
            DateField(
              label: 'Observation date',
              value: date,
              onChanged: (value) => setState(() => date = value),
            ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: widget.crops.any((c) => c['id'] == cropId)
                  ? cropId
                  : null,
              decoration: const InputDecoration(
                labelText: 'Crop record (optional)',
              ),
              hint: const Text('No crop record'),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('No crop record'),
                ),
                ...crops.map(
                  (c) => DropdownMenuItem<String>(
                    value: c['id'],
                    child: Text(
                      '${c['crop_type']}, ${c['variety']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (value) => setState(() => cropId = value),
            ),
          ],
        ),
        FormSection(
          title: 'What you saw',
          note: 'Tap a common condition or write your own.',
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in _conditions)
                  _QuickPick(
                    label: c,
                    selected: fields['condition']!.text == c,
                    onTap: () {
                      setState(() => fields['condition']!.text = c);
                      conditionKey.currentState?.didChange(c);
                      if (conditionKey.currentState?.hasError ?? false) {
                        conditionKey.currentState!.validate();
                      }
                    },
                  ),
              ],
            ),
            TextFormField(
              key: conditionKey,
              controller: fields['condition'],
              maxLength: 160,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Condition'),
              validator: (v) =>
                  v == null || v.trim().isEmpty || v.trim().length > 160
                  ? 'Enter a condition of 1 to 160 characters.'
                  : null,
            ),
            TextFormField(
              controller: fields['issues'],
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Issues (optional)',
                hintText: 'For example: leaf folder on the east side',
              ),
            ),
            TextFormField(
              controller: fields['notes'],
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Field notes (optional)',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
        FormSection(
          title: 'Photo',
          note: widget.hasPhoto && photo == null
              ? 'A photo is already on the server. A new one replaces it.'
              : 'Optional. One clear photo of what you described.',
          children: [
            _PhotoSlot(
              photo: photo,
              label: photo != null || widget.hasPhoto
                  ? 'Replace photo'
                  : 'Take photo',
              onTap: takePhoto,
            ),
            if (message.isNotEmpty) Notice(message),
          ],
        ),
      ],
    );
  }
}

class _QuickPick extends StatelessWidget {
  const _QuickPick({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: selected ? LinangColors.forest : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected ? LinangColors.forest : LinangColors.lineStrong,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14.5,
                color: selected ? Colors.white : LinangColors.forest,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.photo,
    required this.label,
    required this.onTap,
  });
  final Uint8List? photo;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (photo != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Image.memory(
                photo!,
                fit: BoxFit.cover,
                semanticLabel: 'Field photo saved with this observation',
              ),
            ),
          ),
          OutlinedButton.icon(
            onPressed: onTap,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(label),
          ),
        ],
      );
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: CustomPaint(
            painter: const _DashedFrame(),
            child: SizedBox(
              height: 148,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 10,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: LinangColors.harvest100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.photo_camera_outlined,
                      color: LinangColors.forest,
                      size: 26,
                    ),
                  ),
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: LinangColors.forest,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedFrame extends CustomPainter {
  const _DashedFrame();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = LinangColors.lineStrong
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(12),
        ).deflate(.75),
      );
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 12) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedFrame old) => false;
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
      final result = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (mounted) setState(() => position = result);
    } catch (e) {
      if (mounted) setState(() => message = 'Could not capture location. $e');
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = widget.data?['latitude'] != null;
    final lat =
        position?.latitude.toStringAsFixed(6) ??
        widget.data?['latitude']?.toString();
    final lng =
        position?.longitude.toStringAsFixed(6) ??
        widget.data?['longitude']?.toString();
    final accuracy =
        position?.accuracy.toStringAsFixed(1) ??
        widget.data?['location_accuracy']?.toString();
    final accuracyMetres = double.tryParse(accuracy ?? '');
    final accuracyLabel = accuracyMetres == null
        ? null
        : '±${accuracyMetres.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} m';
    return _FormPage(
      title: widget.data == null ? 'Register farm' : 'Edit farm',
      formKey: formKey,
      action: FilledButton(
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
                  'location_accuracy': ?accuracy,
                });
              },
        child: const Text('Save farm'),
      ),
      children: [
        FormSection(
          title: 'Farm',
          children: [
            TextFormField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Farm name'),
              textCapitalization: TextCapitalization.words,
              maxLength: 120,
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Enter a farm name.' : null,
            ),
            TextFormField(
              controller: area,
              decoration: const InputDecoration(
                labelText: 'Area',
                suffixText: 'hectares',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) => (double.tryParse(v ?? '') ?? 0) <= 0
                  ? 'Enter a positive area.'
                  : null,
            ),
          ],
        ),
        FormSection(
          title: 'Location',
          note: 'Stand inside the farm when you capture it.',
          children: [
            _LocationPanel(
              latitude: lat,
              longitude: lng,
              accuracy: accuracyLabel,
              fresh: position != null,
              saved: saved,
            ),
            if (isLowGpsAccuracy(accuracyMetres))
              Notice(
                'Accuracy is $accuracyLabel. Move into the open and capture again.',
                tone: Tone.warning,
              ),
            OutlinedButton.icon(
              onPressed: locating ? null : locate,
              icon: locating
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: LinangColors.forest,
                      ),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                locating
                    ? 'Capturing location…'
                    : lat == null
                    ? 'Capture location'
                    : 'Capture again',
              ),
            ),
            if (message.isNotEmpty) Notice(message),
          ],
        ),
      ],
    );
  }
}

class _LocationPanel extends StatelessWidget {
  const _LocationPanel({
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    required this.fresh,
    required this.saved,
  });
  final String? latitude;
  final String? longitude;
  final String? accuracy;
  final bool fresh;
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final has = latitude != null && longitude != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: has ? LinangColors.forest : LinangColors.paper200,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        spacing: 14,
        children: [
          Icon(
            has ? Icons.location_on : Icons.location_searching,
            color: has ? LinangColors.harvest : LinangColors.inkMuted,
            size: 28,
          ),
          Expanded(
            child: has
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        fresh ? 'Location captured' : 'Saved location',
                        style: const TextStyle(
                          color: LinangColors.forest100,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        '$latitude, $longitude',
                        style: const TextStyle(
                          color: Colors.white,
                          fontFamily: linangDisplayFont,
                          fontWeight: FontWeight.w600,
                          fontSize: 18,
                          letterSpacing: -.2,
                        ),
                      ),
                      if (accuracy != null)
                        Text(
                          'Accuracy $accuracy',
                          style: const TextStyle(color: LinangColors.forest100),
                        ),
                    ],
                  )
                : const Text(
                    'No location yet. The farm needs one before it can be saved.',
                    style: TextStyle(color: LinangColors.inkMuted, height: 1.4),
                  ),
          ),
        ],
      ),
    );
  }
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

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.data == null ? 'Add crop record' : 'Edit crop record',
    formKey: formKey,
    action: FilledButton(
      onPressed: () {
        if (!formKey.currentState!.validate()) return;
        if (harvest.compareTo(planting) < 0) {
          setState(
            () => message = 'Expected harvest must be on or after planting.',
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
    children: [
      FormSection(
        title: 'Crop',
        children: [
          TextFormField(
            controller: type,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Crop type',
              hintText: 'For example: Rice',
            ),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a crop type.' : null,
          ),
          TextFormField(
            controller: variety,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Variety',
              hintText: 'For example: NSIC Rc 222',
            ),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Enter a variety.' : null,
          ),
        ],
      ),
      FormSection(
        title: 'Season',
        children: [
          DateField(
            label: 'Planting date',
            value: planting,
            onChanged: (value) => setState(() {
              planting = value;
              message = '';
            }),
          ),
          DateField(
            label: 'Expected harvest date',
            value: harvest,
            onChanged: (value) => setState(() {
              harvest = value;
              message = '';
            }),
          ),
          if (message.isNotEmpty) Notice(message),
        ],
      ),
    ],
  );
}
