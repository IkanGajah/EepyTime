import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../controllers/timer_controller.dart';
import '../models/bedtime_preset_model.dart';

class BedtimePresetsSection extends StatelessWidget {
  final TimerController controller;
  final Color cardBgColor;
  final Color cardBorderColor;

  const BedtimePresetsSection({
    super.key,
    required this.controller,
    required this.cardBgColor,
    required this.cardBorderColor,
  });

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final ({String label, int hour, int minute, Set<int> days})? result =
    await showDialog<({String label, int hour, int minute, Set<int> days})>(
      context: context,
      builder: (BuildContext dialogContext) {
        return _AddBedtimePresetDialog(
          initialHour: controller.bedtimeHour,
          initialMinute: controller.bedtimeMinute,
          initialDays: controller.bedtimeDays,
        );
      },
    );
    if (result == null || result.days.isEmpty || !context.mounted) return;

    final String time =
        '${result.hour.toString().padLeft(2, '0')}:${result.minute.toString().padLeft(2, '0')}';
    final String label =
    result.label.isEmpty ? 'Jadwal ($time)' : result.label;

    await controller.addBedtimePreset(
      label,
      result.hour,
      result.minute,
      result.days,
    );
    if (context.mounted) {
      _snack(context, 'Preset "$label" berhasil disimpan.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final List<BedtimePresetModel> presets = controller.bedtimePresets;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.bookmarks_outlined, size: 20, color: colorScheme.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Preset Jadwal Tidur',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: () => _showAddDialog(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Tambah Preset'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (presets.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: cardBgColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cardBorderColor),
            ),
            child: const Center(
              child: Text(
                'Belum ada preset jadwal. Tekan "Tambah Preset" untuk membuat baru.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: presets.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (BuildContext context, int index) {
              final BedtimePresetModel preset = presets[index];
              final bool isSelected =
                  preset.hour == controller.bedtimeHour &&
                      preset.minute == controller.bedtimeMinute &&
                      setEquals(preset.days, controller.bedtimeDays);

              return Material(
                color: isSelected
                    ? colorScheme.primaryContainer.withValues(alpha: 0.35)
                    : cardBgColor,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    await controller.applyBedtimePreset(preset);
                    if (context.mounted) {
                      _snack(context, 'Preset "${preset.label}" dipilih.');
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? colorScheme.primary
                            : cardBorderColor,
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: isSelected
                              ? colorScheme.primary
                              : colorScheme.surfaceContainerHighest,
                          foregroundColor: isSelected
                              ? colorScheme.onPrimary
                              : colorScheme.onSurfaceVariant,
                          child: const Icon(Icons.alarm_rounded, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                preset.label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: isSelected
                                      ? colorScheme.primary
                                      : colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${preset.timeText} • ${preset.daysSummary}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (preset.id != null)
                          IconButton(
                            onPressed: () async {
                              await controller.removeBedtimePreset(preset.id!);
                              if (context.mounted) {
                                _snack(
                                  context,
                                  'Preset "${preset.label}" dihapus.',
                                );
                              }
                            },
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: colorScheme.error,
                              size: 20,
                            ),
                            tooltip: 'Hapus Preset',
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _AddBedtimePresetDialog extends StatefulWidget {
  final int initialHour;
  final int initialMinute;
  final Set<int> initialDays;

  const _AddBedtimePresetDialog({
    required this.initialHour,
    required this.initialMinute,
    required this.initialDays,
  });

  @override
  State<_AddBedtimePresetDialog> createState() =>
      _AddBedtimePresetDialogState();
}

class _AddBedtimePresetDialogState extends State<_AddBedtimePresetDialog> {
  final TextEditingController _labelController = TextEditingController();
  late int _hour = widget.initialHour;
  late int _minute = widget.initialMinute;
  late Set<int> _days = Set<int>.of(widget.initialDays);

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  String get _timeText =>
      '${_hour.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')}';

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hour, minute: _minute),
      helpText: 'PILIH JAM TIDUR',
      builder: (BuildContext ctx, Widget? child) {
        return MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _hour = picked.hour;
        _minute = picked.minute;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(
        children: <Widget>[
          Icon(Icons.alarm_add_rounded),
          SizedBox(width: 10),
          Expanded(child: Text('Tambah Preset Jadwal')),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _labelController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Nama Preset',
                hintText: 'Mis. Hari Kerja',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule_rounded),
              label: Text(
                'Jam Tidur: $_timeText',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: List<Widget>.generate(7, (int i) {
                final int day = i + 1;
                return FilterChip(
                  label: Text(BedtimePresetModel.dayShort[i]),
                  selected: _days.contains(day),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (bool selected) {
                    setState(() {
                      if (selected) {
                        _days.add(day);
                      } else if (_days.length > 1) {
                        _days.remove(day);
                      }
                    });
                  },
                );
              }),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop((
          label: _labelController.text.trim(),
          hour: _hour,
          minute: _minute,
          days: _days,
          )),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}