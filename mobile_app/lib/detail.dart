// Read-only view of one observation as the server holds it: what was seen,
// how review went, and the photo.
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'brand.dart';
import 'field_store.dart';
import 'ui.dart';

class ObservationDetail extends StatefulWidget {
  const ObservationDetail({
    super.key,
    required this.data,
    required this.status,
    this.cropLabel,
    this.loadPhoto,
    this.canEdit = false,
  });

  final Json data;
  final Widget status;
  final String? cropLabel;

  /// Fetches the photo from the server; null when the record has none.
  final Future<Uint8List> Function()? loadPhoto;

  /// Pops with `true` when the user chooses to edit.
  final bool canEdit;

  @override
  State<ObservationDetail> createState() => _ObservationDetailState();
}

class _ObservationDetailState extends State<ObservationDetail> {
  late Future<Uint8List>? photo = widget.loadPhoto?.call();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final data = widget.data;
    String value(Object? v) => '${v ?? ''}'.trim();
    final note = value(data['correction_note']);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Observation'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(gutter, 24, gutter, 32),
        children: [
          Semantics(
            header: true,
            child: Text(value(data['condition']), style: text.headlineMedium),
          ),
          const SizedBox(height: 6),
          Text(
            formatDate(data['observed_on']),
            style: text.bodyLarge?.copyWith(color: LinangColors.inkMuted),
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: widget.status),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 20),
            Notice(
              'Reviewer: $note',
              tone: Tone.danger,
              icon: Icons.rate_review_outlined,
            ),
          ],
          const SizedBox(height: 24),
          Surface(
            children: [
              _Line('Crop record', widget.cropLabel ?? 'None'),
              _Line(
                'Issues',
                value(data['issues']).isEmpty ? 'None noted' : data['issues'],
              ),
              _Line(
                'Field notes',
                value(data['notes']).isEmpty ? 'None' : data['notes'],
              ),
              _Line('Version', value(data['version'])),
            ],
          ),
          const SizedBox(height: 28),
          Text('Photo', style: text.titleLarge),
          const SizedBox(height: 12),
          _photo(),
        ],
      ),
      bottomNavigationBar: widget.canEdit
          ? ActionBar(
              note: 'The reviewer asked for a correction.',
              child: FilledButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Correct observation'),
              ),
            )
          : null,
    );
  }

  Widget _photo() {
    if (photo == null) {
      return const EmptyNote(
        title: 'No photo',
        body: 'This observation was saved without a photo.',
      );
    }
    return FutureBuilder<Uint8List>(
      future: photo,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              snapshot.data!,
              fit: BoxFit.cover,
              semanticLabel: 'Field photo for this observation',
            ),
          );
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const EmptyNote(
                title: 'Photo not loaded',
                body: 'The photo is on the server. Connect to the internet to view it.',
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => photo = widget.loadPhoto?.call()),
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          );
        }
        return Container(
          height: 220,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: LinangColors.paper200,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: LinangColors.forest,
                ),
              ),
              Text(
                'Loading photo…',
                style: TextStyle(color: LinangColors.inkMuted),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final Object? value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: LinangColors.inkMuted,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text('$value', style: const TextStyle(fontSize: 16, height: 1.4)),
      ],
    ),
  );
}
