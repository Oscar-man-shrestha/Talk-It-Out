import 'package:dio/dio.dart';
import 'package:talk_it_out/core/api/api_guard.dart';
import 'package:talk_it_out/core/api/endpoints.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';

/// Someone who viewed your profile (Run 149, `API.md` 88).
class ProfileViewer {
  const ProfileViewer({
    required this.id,
    required this.name,
    this.handle,
    this.headline = '',
    this.avatarUrl,
    required this.viewedAt,
  });

  final String id;
  final String name;
  final String? handle;
  final String headline;
  final String? avatarUrl;
  final DateTime viewedAt;

  factory ProfileViewer.fromJson(Map<String, dynamic> j) => ProfileViewer(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    handle: j['handle'] as String?,
    headline: j['headline'] as String? ?? '',
    avatarUrl: j['avatar_url'] as String?,
    viewedAt:
        DateTime.tryParse(j['viewed_at'] as String? ?? '') ?? DateTime.now(),
  );
}

class ProfileViews {
  const ProfileViews({
    required this.count,
    required this.locked,
    required this.viewers,
  });

  /// People who viewed your profile in the last 30 days.
  final int count;

  /// True without Premium: the count shows, the names do not.
  final bool locked;
  final List<ProfileViewer> viewers;
}

/// Status of a Labs idea.
enum IdeaStatus {
  inLabs('in_labs', 'In Labs now'),
  planned('planned', 'Planned'),
  idea('idea', 'Idea'),
  shipped('shipped', 'Shipped');

  const IdeaStatus(this.id, this.label);
  final String id;
  final String label;

  static IdeaStatus of(String? id) =>
      values.firstWhere((s) => s.id == id, orElse: () => idea);
}

/// A feature in Premium Labs (`API.md` 89).
class LabsIdea {
  const LabsIdea({
    required this.id,
    required this.title,
    required this.detail,
    required this.status,
    required this.votes,
    required this.voted,
    this.mine = false,
  });

  final String id;
  final String title;
  final String detail;
  final IdeaStatus status;
  final int votes;
  final bool voted;
  final bool mine;

  LabsIdea copyWith({int? votes, bool? voted}) => LabsIdea(
    id: id,
    title: title,
    detail: detail,
    status: status,
    votes: votes ?? this.votes,
    voted: voted ?? this.voted,
    mine: mine,
  );

  factory LabsIdea.fromJson(Map<String, dynamic> j) => LabsIdea(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    detail: j['detail'] as String? ?? '',
    status: IdeaStatus.of(j['status'] as String?),
    votes: (j['votes'] as num?)?.toInt() ?? 0,
    voted: j['voted'] == true,
    mine: j['mine'] == true,
  );
}

/// Premium extras (Run 149): profile views, a pinned post and Labs.
abstract class ExtrasRepository {
  Future<ProfileViews> profileViews();

  /// Pin one of your posts to the top of your profile; null unpins.
  Future<void> pinPost(String? postId);

  Future<List<LabsIdea>> labsIdeas();

  Future<void> vote(String ideaId, {required bool on});

  Future<LabsIdea> suggestIdea(String title, String detail);
}

class ApiExtrasRepository implements ExtrasRepository {
  ApiExtrasRepository(this._dio);
  final Dio _dio;

  @override
  Future<ProfileViews> profileViews() => guardApi(() async {
    final j = asJsonMap((await _dio.get(Endpoints.myProfileViews)).data);
    return ProfileViews(
      count: (j['count'] as num?)?.toInt() ?? 0,
      locked: j['locked'] == true,
      viewers: [
        for (final v in (j['viewers'] as List? ?? const []))
          if (v is Map<String, dynamic>) ProfileViewer.fromJson(v),
      ],
    );
  });

  @override
  Future<void> pinPost(String? postId) => guardApi(() async {
    await _dio.put(Endpoints.myPinnedPost, data: {'post_id': postId});
  });

  @override
  Future<List<LabsIdea>> labsIdeas() => guardApi(() async {
    final j = asJsonMap((await _dio.get(Endpoints.labsIdeas)).data);
    return [
      for (final v in (j['items'] as List? ?? const []))
        if (v is Map<String, dynamic>) LabsIdea.fromJson(v),
    ];
  });

  @override
  Future<void> vote(String ideaId, {required bool on}) => guardApi(() async {
    final path = Endpoints.labsVote(ideaId);
    on ? await _dio.post(path) : await _dio.delete(path);
  });

  @override
  Future<LabsIdea> suggestIdea(String title, String detail) =>
      guardApi(() async {
        final r = await _dio.post(
          Endpoints.labsIdeas,
          data: {'title': title, 'detail': detail},
        );
        return LabsIdea.fromJson(asJsonMap(r.data));
      });
}

/// The demo version (`USE_MOCK`): in memory, Premium assumed.
class MockExtrasRepository implements ExtrasRepository {
  final _ideas = <LabsIdea>[
    const LabsIdea(
      id: 'i1',
      title: 'Voice notes in groups',
      detail: 'Send a short voice note; it is transcribed and rewritten like any message.',
      status: IdeaStatus.inLabs,
      votes: 42,
      voted: false,
    ),
    const LabsIdea(
      id: 'i2',
      title: 'Study rooms',
      detail: 'Live rooms where a group works together with a shared timer.',
      status: IdeaStatus.planned,
      votes: 31,
      voted: true,
    ),
    const LabsIdea(
      id: 'i3',
      title: 'Events and RSVPs',
      detail: 'Post a meetup or hackathon and let people RSVP.',
      status: IdeaStatus.planned,
      votes: 27,
      voted: false,
    ),
    const LabsIdea(
      id: 'i4',
      title: 'Stories',
      detail: 'Share a short daily update that disappears after 24 hours.',
      status: IdeaStatus.idea,
      votes: 12,
      voted: false,
    ),
  ];
  String? _pinned;

  String? get pinned => _pinned;

  @override
  Future<ProfileViews> profileViews() async => ProfileViews(
    count: 3,
    locked: false,
    viewers: [
      ProfileViewer(
        id: 'u2',
        name: 'Kabir Mehta',
        handle: 'kabir',
        headline: 'Backend Engineer',
        viewedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
      ProfileViewer(
        id: 'u5',
        name: 'Ananya Rao',
        headline: 'ML student',
        viewedAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
      ProfileViewer(
        id: 'u8',
        name: 'Rohan Iyer',
        headline: 'Designer',
        viewedAt: DateTime.now().subtract(const Duration(days: 3)),
      ),
    ],
  );

  @override
  Future<void> pinPost(String? postId) async => _pinned = postId;

  @override
  Future<List<LabsIdea>> labsIdeas() async => List.of(_ideas);

  @override
  Future<void> vote(String ideaId, {required bool on}) async {
    final i = _ideas.indexWhere((x) => x.id == ideaId);
    if (i < 0) {
      throw const RepositoryException(
        code: 'not_found',
        message: 'We could not find that idea.',
      );
    }
    final x = _ideas[i];
    if (x.voted == on) return;
    _ideas[i] = x.copyWith(voted: on, votes: x.votes + (on ? 1 : -1));
  }

  @override
  Future<LabsIdea> suggestIdea(String title, String detail) async {
    if (title.trim().length < 4) {
      throw const RepositoryException(
        code: 'validation',
        message: 'Give your idea a short title.',
      );
    }
    final idea = LabsIdea(
      id: 'i${_ideas.length + 1}',
      title: title.trim(),
      detail: detail.trim(),
      status: IdeaStatus.idea,
      votes: 1,
      voted: true,
      mine: true,
    );
    _ideas.add(idea);
    return idea;
  }
}
