/// How your own question is doing (Run 159, `API.md` 97). Free: counts.
/// Premium: opens per day for 7 days and readers by branch (totals only,
/// groups of 3 or more, from 5 readers on).
class PostInsights {
  const PostInsights({
    required this.views,
    required this.saves,
    required this.likes,
    required this.answers,
    this.premium = false,
    this.viewsByDay,
    this.audienceTotal,
    this.audience,
  });

  factory PostInsights.fromJson(Map<String, dynamic> json) {
    final days = json['views_by_day'];
    final audience = json['audience'];
    return PostInsights(
      views: (json['views'] as num?)?.toInt() ?? 0,
      saves: (json['saves'] as num?)?.toInt() ?? 0,
      likes: (json['likes'] as num?)?.toInt() ?? 0,
      answers: (json['answers'] as num?)?.toInt() ?? 0,
      premium: json['premium'] == true,
      viewsByDay: days is List
          ? [
              for (final d in days)
                if (d is Map)
                  (
                    day: d['day'] as String? ?? '',
                    views: (d['views'] as num?)?.toInt() ?? 0,
                  ),
            ]
          : null,
      audienceTotal: audience is Map
          ? (audience['total'] as num?)?.toInt()
          : null,
      audience: audience is Map && audience['groups'] is List
          ? [
              for (final g in audience['groups'] as List)
                if (g is Map)
                  (
                    label: g['label'] as String? ?? 'Other',
                    people: (g['people'] as num?)?.toInt() ?? 0,
                  ),
            ]
          : null,
    );
  }

  final int views;
  final int saves;
  final int likes;
  final int answers;

  /// The caller has Premium: [viewsByDay] is filled, [audience] when
  /// enough people have read it.
  final bool premium;
  final List<({String day, int views})>? viewsByDay;
  final int? audienceTotal;
  final List<({String label, int people})>? audience;
}
