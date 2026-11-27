import 'package:dio/dio.dart';
import 'package:talk_it_out/core/api/api_guard.dart';
import 'package:talk_it_out/core/api/endpoints.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/mock/mock_ids.dart';
import 'package:talk_it_out/core/mock/run_mock.dart';

// Premium for every member (API.md 77-80): the daily digest, "Your voice"
// stats, scheduled messages and reminders. Everything here is either what
// the group already sees (published text, never who wrote an anonymous
// message) or the member's own data.

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;
int _int(Object? v) => v is num ? v.toInt() : 0;
List<String> _strings(Object? v) =>
    v is List ? v.whereType<String>().toList() : const [];

/// One group in the digest.
class DigestGroup {
  const DigestGroup({
    required this.groupId,
    required this.agenda,
    required this.role,
    required this.newMessages,
    required this.waitingForReview,
    required this.highlights,
    required this.openQuestions,
    required this.keyTopics,
    this.lastActivity,
  });

  factory DigestGroup.fromJson(Map<String, dynamic> j) => DigestGroup(
    groupId: j['group_id'] as String? ?? '',
    agenda: j['agenda'] as String? ?? '',
    role: j['role'] as String? ?? 'contributor',
    newMessages: _int(j['new_messages']),
    waitingForReview: j['waiting_for_review'] is num
        ? (j['waiting_for_review'] as num).toInt()
        : null,
    highlights: _strings(j['highlights']),
    openQuestions: _strings(j['open_questions']),
    keyTopics: _strings(j['key_topics']),
    lastActivity: _date(j['last_activity']),
  );

  final String groupId;
  final String agenda;
  final String role;
  final int newMessages;

  /// Only for groups you lead; null otherwise.
  final int? waitingForReview;
  final List<String> highlights;
  final List<String> openQuestions;
  final List<String> keyTopics;
  final DateTime? lastActivity;

  bool get leads => role == 'controller';
}

/// Everything new across your groups (API.md 78).
class Digest {
  const Digest({
    required this.hours,
    required this.totalNewMessages,
    required this.activeGroups,
    required this.toReview,
    required this.myPending,
    required this.myAccepted,
    required this.myRejected,
    required this.remindersDue,
    required this.groups,
  });

  factory Digest.fromJson(Map<String, dynamic> j) {
    final mine = j['my_messages'] is Map
        ? asJsonMap(j['my_messages'])
        : const <String, dynamic>{};
    return Digest(
      hours: _int(j['hours']),
      totalNewMessages: _int(j['total_new_messages']),
      activeGroups: _int(j['active_groups']),
      toReview: _int(j['to_review']),
      myPending: _int(mine['pending']),
      myAccepted: _int(mine['accepted']),
      myRejected: _int(mine['rejected']),
      remindersDue: _int(j['reminders_due']),
      groups: (j['groups'] is List ? j['groups'] as List : const [])
          .map((e) => DigestGroup.fromJson(asJsonMap(e)))
          .toList(),
    );
  }

  final int hours;
  final int totalNewMessages;
  final int activeGroups;
  final int toReview;
  final int myPending;
  final int myAccepted;
  final int myRejected;
  final int remindersDue;
  final List<DigestGroup> groups;
}

class WeekCount {
  const WeekCount(this.weekStart, this.sent, this.accepted);
  final DateTime weekStart;
  final int sent;
  final int accepted;
}

class GroupCount {
  const GroupCount(this.groupId, this.agenda, this.sent, this.accepted);
  final String groupId;
  final String agenda;
  final int sent;
  final int accepted;
}

/// "Your voice": stats on your own messages only (API.md 78).
class VoiceStats {
  const VoiceStats({
    required this.sent,
    required this.accepted,
    required this.rejected,
    required this.pending,
    required this.anonymous,
    required this.acceptanceRate,
    required this.medianWaitMinutes,
    required this.meaningKept,
    required this.rewriteTone,
    required this.weeks,
    required this.groups,
  });

  factory VoiceStats.fromJson(Map<String, dynamic> j) => VoiceStats(
    sent: _int(j['sent']),
    accepted: _int(j['accepted']),
    rejected: _int(j['rejected']),
    pending: _int(j['pending']),
    anonymous: _int(j['anonymous']),
    acceptanceRate: (j['acceptance_rate'] as num?)?.toDouble(),
    medianWaitMinutes: (j['median_wait_minutes'] as num?)?.toInt(),
    meaningKept: (j['meaning_kept'] as num?)?.toDouble(),
    rewriteTone: j['rewrite_tone'] as String? ?? 'professional',
    weeks: (j['weeks'] is List ? j['weeks'] as List : const [])
        .map(asJsonMap)
        .map(
          (w) => WeekCount(
            _date(w['week_start']) ?? DateTime.now(),
            _int(w['sent']),
            _int(w['accepted']),
          ),
        )
        .toList(),
    groups: (j['groups'] is List ? j['groups'] as List : const [])
        .map(asJsonMap)
        .map(
          (g) => GroupCount(
            g['group_id'] as String? ?? '',
            g['agenda'] as String? ?? '',
            _int(g['sent']),
            _int(g['accepted']),
          ),
        )
        .toList(),
  );

  final int sent;
  final int accepted;
  final int rejected;
  final int pending;
  final int anonymous;
  final double? acceptanceRate;
  final int? medianWaitMinutes;
  final double? meaningKept;
  final String rewriteTone;
  final List<WeekCount> weeks;
  final List<GroupCount> groups;
}

/// A message waiting to be sent later (API.md 79).
class ScheduledMessage {
  const ScheduledMessage({
    required this.id,
    required this.groupId,
    required this.groupAgenda,
    required this.text,
    required this.isAnonymous,
    required this.sendAt,
  });

  factory ScheduledMessage.fromJson(Map<String, dynamic> j) => ScheduledMessage(
    id: j['id'] as String? ?? '',
    groupId: j['group_id'] as String? ?? '',
    groupAgenda: j['group_agenda'] as String?,
    text: j['text'] as String? ?? '',
    isAnonymous: j['is_anonymous'] == true,
    sendAt: _date(j['send_at']) ?? DateTime.now(),
  );

  final String id;
  final String groupId;
  final String? groupAgenda;

  /// Your own draft, shown only to you.
  final String text;
  final bool isAnonymous;
  final DateTime sendAt;
}

/// A reminder about a published message (API.md 80).
class Reminder {
  const Reminder({
    required this.id,
    required this.groupId,
    required this.groupAgenda,
    required this.messageId,
    required this.text,
    required this.remindAt,
  });

  factory Reminder.fromJson(Map<String, dynamic> j) => Reminder(
    id: j['id'] as String? ?? '',
    groupId: j['group_id'] as String? ?? '',
    groupAgenda: j['group_agenda'] as String?,
    messageId: j['message_id'] as String? ?? '',
    text: j['text'] as String?,
    remindAt: _date(j['remind_at']) ?? DateTime.now(),
  );

  final String id;
  final String groupId;
  final String? groupAgenda;
  final String messageId;

  /// The published text (what the whole group sees).
  final String? text;
  final DateTime remindAt;
}

abstract class MemberPremiumRepository {
  Future<Digest> digest({int hours = 24});
  Future<VoiceStats> stats();
  Future<List<ScheduledMessage>> scheduled();
  Future<ScheduledMessage> schedule(
    String groupId, {
    required String text,
    required bool isAnonymous,
    required DateTime sendAt,
  });
  Future<void> cancelScheduled(String id);
  Future<List<Reminder>> reminders();
  Future<Reminder> remind(
    String groupId,
    String messageId, {
    required DateTime at,
  });
  Future<void> cancelReminder(String id);
}

class ApiMemberPremiumRepository implements MemberPremiumRepository {
  ApiMemberPremiumRepository(this._dio);

  final Dio _dio;

  @override
  Future<Digest> digest({int hours = 24}) => guardApi(() async {
    final r = await _dio.get(
      Endpoints.myDigest,
      queryParameters: {'hours': hours},
    );
    return Digest.fromJson(asJsonMap(r.data));
  });

  @override
  Future<VoiceStats> stats() => guardApi(() async {
    final r = await _dio.get(Endpoints.myStats);
    return VoiceStats.fromJson(asJsonMap(r.data));
  });

  @override
  Future<List<ScheduledMessage>> scheduled() => guardApi(() async {
    final r = await _dio.get(Endpoints.myScheduled);
    final items = asJsonMap(r.data)['items'];
    return (items is List ? items : const [])
        .map((e) => ScheduledMessage.fromJson(asJsonMap(e)))
        .toList();
  });

  @override
  Future<ScheduledMessage> schedule(
    String groupId, {
    required String text,
    required bool isAnonymous,
    required DateTime sendAt,
  }) => guardApi(() async {
    final r = await _dio.post(
      Endpoints.scheduleMessage(groupId),
      data: {
        'text': text,
        'is_anonymous': isAnonymous,
        'send_at': sendAt.toUtc().toIso8601String(),
      },
    );
    return ScheduledMessage.fromJson(asJsonMap(r.data));
  });

  @override
  Future<void> cancelScheduled(String id) => guardApi(() async {
    await _dio.delete(Endpoints.myScheduledItem(id));
  });

  @override
  Future<List<Reminder>> reminders() => guardApi(() async {
    final r = await _dio.get(Endpoints.myReminders);
    final items = asJsonMap(r.data)['items'];
    return (items is List ? items : const [])
        .map((e) => Reminder.fromJson(asJsonMap(e)))
        .toList();
  });

  @override
  Future<Reminder> remind(
    String groupId,
    String messageId, {
    required DateTime at,
  }) => guardApi(() async {
    final r = await _dio.post(
      Endpoints.remindMessage(groupId, messageId),
      data: {'remind_at': at.toUtc().toIso8601String()},
    );
    return Reminder.fromJson(asJsonMap(r.data));
  });

  @override
  Future<void> cancelReminder(String id) => guardApi(() async {
    await _dio.delete(Endpoints.myReminderItem(id));
  });
}

/// Demo data for the mock build (USE_MOCK=true).
class MockMemberPremiumRepository implements MemberPremiumRepository {
  MockMemberPremiumRepository(this._controls);

  final MockControls _controls;
  final List<ScheduledMessage> _scheduled = [];
  final List<Reminder> _reminders = [];
  var _next = 1;

  static const _agendas = {
    MockIds.notesGroup: 'Making NLP notes',
    MockIds.dashboardGroup: 'Dashboard improvements',
  };

  @override
  Future<Digest> digest({int hours = 24}) => runMock(
    _controls,
    () => Digest(
      hours: hours,
      totalNewMessages: 9,
      activeGroups: 2,
      toReview: 6,
      myPending: 1,
      myAccepted: 2,
      myRejected: 0,
      remindersDue: _reminders.length,
      groups: const [
        DigestGroup(
          groupId: MockIds.dashboardGroup,
          agenda: 'Dashboard improvements',
          role: 'controller',
          newMessages: 5,
          waitingForReview: 6,
          highlights: [
            'Could we label the filters so new people know what each one does?',
            'Loading the weekly chart takes too long on a phone.',
          ],
          openQuestions: ['Should the export button move to the top bar?'],
          keyTopics: ['filters', 'charts', 'export'],
        ),
        DigestGroup(
          groupId: MockIds.notesGroup,
          agenda: 'Making NLP notes',
          role: 'contributor',
          newMessages: 4,
          waitingForReview: null,
          highlights: [
            'The glossary now includes pipeline status words.',
            'Next we should collect one off-topic example.',
          ],
          openQuestions: ['Who can double check the attention equations?'],
          keyTopics: ['glossary', 'attention', 'examples'],
        ),
      ],
    ),
  );

  @override
  Future<VoiceStats> stats() => runMock(_controls, () {
    final now = DateTime.now();
    final monday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: now.weekday - 1));
    const sent = [2, 4, 3, 6, 5, 8, 7, 9];
    const accepted = [2, 3, 3, 5, 4, 7, 6, 8];
    return VoiceStats(
      sent: 44,
      accepted: 38,
      rejected: 3,
      pending: 3,
      anonymous: 11,
      acceptanceRate: 0.93,
      medianWaitMinutes: 42,
      meaningKept: 0.91,
      rewriteTone: 'professional',
      weeks: [
        for (var i = 0; i < 8; i++)
          WeekCount(
            monday.subtract(Duration(days: 7 * (7 - i))),
            sent[i],
            accepted[i],
          ),
      ],
      groups: const [
        GroupCount(MockIds.notesGroup, 'Making NLP notes', 29, 26),
        GroupCount(MockIds.dashboardGroup, 'Dashboard improvements', 15, 12),
      ],
    );
  });

  @override
  Future<List<ScheduledMessage>> scheduled() =>
      runMock(_controls, () => [..._scheduled]);

  @override
  Future<ScheduledMessage> schedule(
    String groupId, {
    required String text,
    required bool isAnonymous,
    required DateTime sendAt,
  }) => runMock(_controls, () {
    if (!sendAt.isAfter(DateTime.now())) {
      throw const RepositoryException(
        code: 'validation',
        message: 'The send time must be in the future.',
      );
    }
    final item = ScheduledMessage(
      id: 's${_next++}',
      groupId: groupId,
      groupAgenda: _agendas[groupId],
      text: text.trim(),
      isAnonymous: isAnonymous,
      sendAt: sendAt,
    );
    _scheduled
      ..add(item)
      ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
    return item;
  });

  @override
  Future<void> cancelScheduled(String id) =>
      runMock(_controls, () => _scheduled.removeWhere((s) => s.id == id));

  @override
  Future<List<Reminder>> reminders() =>
      runMock(_controls, () => [..._reminders]);

  @override
  Future<Reminder> remind(
    String groupId,
    String messageId, {
    required DateTime at,
  }) => runMock(_controls, () {
    _reminders.removeWhere((r) => r.messageId == messageId);
    final item = Reminder(
      id: 'r${_next++}',
      groupId: groupId,
      groupAgenda: _agendas[groupId],
      messageId: messageId,
      text: null,
      remindAt: at,
    );
    _reminders
      ..add(item)
      ..sort((a, b) => a.remindAt.compareTo(b.remindAt));
    return item;
  });

  @override
  Future<void> cancelReminder(String id) =>
      runMock(_controls, () => _reminders.removeWhere((r) => r.id == id));
}
