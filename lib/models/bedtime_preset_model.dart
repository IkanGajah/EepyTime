class BedtimePresetModel {
  final int? id;
  final String label;
  final int hour;
  final int minute;
  final Set<int> days;
  final String createdAt;

  const BedtimePresetModel({
    this.id,
    required this.label,
    required this.hour,
    required this.minute,
    required this.days,
    required this.createdAt,
  });

  static const List<String> dayShort = <String>[
    'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min',
  ];

  String get timeText =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  String get daysSummary => summarizeDays(days);

  static String summarizeDays(Set<int> days) {
    if (days.length == 7) return 'Setiap hari';
    if (days.length == 5 && <int>{1, 2, 3, 4, 5}.containsAll(days)) {
      return 'Sen–Jum';
    }
    if (days.length == 2 && <int>{6, 7}.containsAll(days)) return 'Sab–Min';
    final List<int> sorted = days.toList()..sort();
    return sorted.map((int d) => dayShort[d - 1]).join(', ');
  }

  Map<String, dynamic> toMap() {
    final List<int> sorted = days.toList()..sort();
    final Map<String, dynamic> map = <String, dynamic>{
      'label': label,
      'hour': hour,
      'minute': minute,
      'days': sorted.join(','),
      'created_at': createdAt,
    };
    if (id != null) map['id'] = id;
    return map;
  }

  factory BedtimePresetModel.fromMap(Map<String, dynamic> map) {
    final Set<int> parsedDays = ((map['days'] as String?) ?? '')
        .split(',')
        .map((String s) => int.tryParse(s.trim()))
        .whereType<int>()
        .where((int d) => d >= 1 && d <= 7)
        .toSet();
    return BedtimePresetModel(
      id: map['id'] as int?,
      label: (map['label'] as String?) ?? '',
      hour: (map['hour'] as num?)?.toInt() ?? 22,
      minute: (map['minute'] as num?)?.toInt() ?? 0,
      days: parsedDays.isEmpty ? <int>{1, 2, 3, 4, 5, 6, 7} : parsedDays,
      createdAt: (map['created_at'] as String?) ?? '',
    );
  }
}