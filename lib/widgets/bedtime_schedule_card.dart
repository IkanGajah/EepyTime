import 'package:flutter/material.dart';

import '../controllers/timer_controller.dart';

class BedtimeScheduleCard extends StatelessWidget {
  final TimerController controller;
  final Color cardBgColor;
  final Color cardBorderColor;

  const BedtimeScheduleCard({
    super.key,
    required this.controller,
    required this.cardBgColor,
    required this.cardBorderColor,
  });

  static const List<String> _dayShort = <String>[
    'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min',
  ];

  static String _two(int v) => v.toString().padLeft(2, '0');

  String _formatNext(DateTime next) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime nextDay = DateTime(next.year, next.month, next.day);
    final int diffDays = nextDay.difference(today).inDays;
    final String time = '${_two(next.hour)}:${_two(next.minute)}';
    if (diffDays == 0) return 'Hari ini, $time';
    if (diffDays == 1) return 'Besok, $time';
    return '${_dayShort[next.weekday - 1]}, $time';
  }

  Future<void> _pickTime(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: controller.bedtimeHour,
        minute: controller.bedtimeMinute,
      ),
      helpText: 'PILIH JAM TIDUR',
      builder: (BuildContext ctx, Widget? child) {
        return MediaQuery(
          data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked != null) {
      await controller.updateBedtimeSchedule(
        hour: picked.hour,
        minute: picked.minute,
      );
    }
  }

  void _toggleDay(int day) {
    final Set<int> days = Set<int>.of(controller.bedtimeDays);
    if (days.contains(day)) {
      if (days.length == 1) return; // minimal satu hari aktif
      days.remove(day);
    } else {
      days.add(day);
    }
    controller.updateBedtimeSchedule(days: days);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.alarm_rounded, size: 20, color: colorScheme.primary),
            const SizedBox(width: 8),
            const Text(
              'Jadwal Tidur',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildCard(context),
      ],
    );
  }

  Widget _buildCard(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final bool enabled = controller.bedtimeEnabled;
    final DateTime? next = controller.bedtimeNextTrigger;
    final String timeText =
        '${_two(controller.bedtimeHour)}:${_two(controller.bedtimeMinute)}';

    return Material(
      color: cardBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cardBorderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SwitchListTile(
            secondary: Icon(Icons.alarm_rounded, color: colorScheme.primary),
            title: const Text(
              'Aktifkan Jadwal Tidur',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              enabled && next != null
                  ? 'Berikutnya: ${_formatNext(next)}'
                  : 'Otomatis meredam suara & mengunci layar pada jam yang '
                  'ditentukan.',
              style: const TextStyle(fontSize: 12.5),
            ),
            value: enabled,
            onChanged: (bool val) =>
                controller.updateBedtimeSchedule(enabled: val),
          ),
          Divider(height: 1, color: cardBorderColor),
          ListTile(
            leading: Icon(Icons.schedule_rounded, color: colorScheme.primary),
            title: const Text(
              'Jam Tidur',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            trailing: Text(
              timeText,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color:
                enabled ? colorScheme.primary : colorScheme.onSurfaceVariant,
              ),
            ),
            onTap: () => _pickTime(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: List<Widget>.generate(7, (int i) {
                final int day = i + 1; // 1 = Senin ... 7 = Minggu
                return FilterChip(
                  label: Text(_dayShort[i]),
                  selected: controller.bedtimeDays.contains(day),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _toggleDay(day),
                );
              }),
            ),
          ),
          if (enabled && !controller.isAdminActive)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                'Izin Kunci Layar belum aktif, jadi pada jam tidur hanya suara '
                    'yang akan diredam.',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: Colors.amber.shade400,
                ),
              ),
            ),
        ],
      ),
    );
  }
}