import 'package:talk_it_out/features/feed/data/post.dart';
import 'package:talk_it_out/features/profile/data/profile.dart';

String _str(Object? v, [String fallback = '']) => v is String ? v : fallback;
String? _strOrNull(Object? v) => v is String && v.isNotEmpty ? v : null;
int _int(Object? v) => v is num ? v.toInt() : 0;
List<Map<String, dynamic>> _maps(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is Map) Map<String, dynamic>.from(x),
];

/// One person in search results or suggestions (`API.md` 52).
class PersonResult {
  const PersonResult({
    required this.id,
    required this.name,
    this.handle,
    this.headline = '',
    this.avatarUrl,
    this.sharedGroups = 0,
    this.inGroup = false,
    this.match,
    this.reason,
  });

  factory PersonResult.fromJson(Map<String, dynamic> json) => PersonResult(
    id: _str(json['id']),
    name: _str(json['name'], 'Someone'),
    handle: _strOrNull(json['handle']),
    headline: _str(json['headline']),
    avatarUrl: _strOrNull(json['avatar_url']),
    sharedGroups: _int(json['shared_groups']),
    inGroup: json['in_group'] == true,
    match: _strOrNull(json['match']),
    reason: _strOrNull(json['reason']),
  );

  final String id;
  final String name;

  /// The chosen @handle, or null when the person has not picked one.
  final String? handle;
  final String headline;
  final String? avatarUrl;
  final int sharedGroups;
  final bool inGroup;

  /// exact, prefix, similar or sounds_like.
  final String? match;

  /// Why a suggestion is shown ("In 2 of your groups").
  final String? reason;

  /// The grey line under the name, like Instagram: handle, then context.
  String get subtitle {
    final parts = <String>[
      if (handle != null) '@$handle',
      if (headline.isNotEmpty) headline,
      if (reason != null)
        reason!
      else if (sharedGroups > 0)
        sharedGroups == 1
            ? 'In 1 of your groups'
            : 'In $sharedGroups of your groups',
    ];
    return parts.join(' · ');
  }

  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }
}

class PeopleSearchResult {
  const PeopleSearchResult({required this.items, this.similarOnly = false});

  factory PeopleSearchResult.fromJson(Map<String, dynamic> json) =>
      PeopleSearchResult(
        items: _maps(json['items']).map(PersonResult.fromJson).toList(),
        similarOnly: json['similar_only'] == true,
      );

  final List<PersonResult> items;

  /// Nothing matched exactly: the list shows similar names.
  final bool similarOnly;
}

/// One feed interest (`API.md` 54).
class InterestOption {
  const InterestOption({
    required this.id,
    required this.label,
    required this.icon,
    this.blurb = '',
  });

  factory InterestOption.fromJson(Map<String, dynamic> json) => InterestOption(
    id: _str(json['id']),
    label: _str(json['label']),
    icon: _str(json['icon']),
    blurb: _str(json['blurb']),
  );

  final String id;
  final String label;

  /// Icon name, drawn with `interestIcon` (never an emoji).
  final String icon;
  final String blurb;
}

class InterestState {
  const InterestState({
    required this.picked,
    required this.chosen,
    required this.available,
    this.personalized = true,
    this.custom = const [],
    this.popular = const [],
  });

  factory InterestState.fromJson(Map<String, dynamic> json) => InterestState(
    picked: [
      if (json['interests'] is List)
        for (final x in json['interests'] as List)
          if (x is String) x,
    ],
    chosen: json['chosen'] == true,
    available: _maps(json['available']).map(InterestOption.fromJson).toList(),
    personalized: json['personalized'] != false,
    custom: [
      if (json['custom'] is List)
        for (final x in json['custom'] as List)
          if (x is String) x,
    ],
    popular: [
      for (final m in _maps(json['popular']))
        if (m['label'] is String)
          PopularInterest(m['label'] as String, _int(m['users'])),
    ],
  );

  final List<String> picked;

  /// Own-words interests many people share (Run 148, `API.md` 83), with
  /// spellings like "crs", "cars" and "Cars" merged into one.
  final List<PopularInterest> popular;

  /// Interests in the person's own words (`API.md` 83).
  final List<String> custom;

  /// The person has been through the picker (even if they skipped it).
  final bool chosen;
  final List<InterestOption> available;

  /// False when the person turned personalisation off (`API.md` 57).
  final bool personalized;

  InterestOption? byId(String id) {
    for (final option in available) {
      if (option.id == id) return option;
    }
    return null;
  }
}

class PopularInterest {
  const PopularInterest(this.label, this.users);
  final String label;
  final int users;
}

/// Matches the server's merge for the obvious cases, so "cars" is not
/// added twice when "Cars" is already there: case, spaces and a plural s.
String interestKey(String phrase) {
  final words = phrase.toLowerCase().trim().split(RegExp(r'\s+'));
  return [
    for (final w in words)
      if (w.length > 3 && w.endsWith('s') && !w.endsWith('ss'))
        w.substring(0, w.length - 1)
      else
        w,
  ].join(' ');
}

class HandleState {
  const HandleState({this.handle, this.suggestions = const []});

  factory HandleState.fromJson(Map<String, dynamic> json) => HandleState(
    handle: _strOrNull(json['handle']),
    suggestions: [
      if (json['suggestions'] is List)
        for (final x in json['suggestions'] as List)
          if (x is String) x,
    ],
  );

  final String? handle;
  final List<String> suggestions;
}

class HandleCheck {
  const HandleCheck({
    required this.handle,
    required this.available,
    this.problem,
    this.suggestions = const [],
  });

  factory HandleCheck.fromJson(Map<String, dynamic> json) => HandleCheck(
    handle: _str(json['handle']),
    available: json['available'] == true,
    problem: _strOrNull(json['problem']),
    suggestions: [
      if (json['suggestions'] is List)
        for (final x in json['suggestions'] as List)
          if (x is String) x,
    ],
  );

  final String handle;
  final bool available;
  final String? problem;
  final List<String> suggestions;
}

/// Why a post is in For You (`API.md` 55).
class FeedReason {
  const FeedReason({required this.kind, required this.text, this.interest});

  factory FeedReason.fromJson(Map<String, dynamic> json) => FeedReason(
    kind: _str(json['kind'], 'new'),
    text: _str(json['text']),
    interest: _strOrNull(json['interest']),
  );

  final String kind;
  final String text;
  final String? interest;
}

class RankedPost {
  const RankedPost({
    required this.post,
    this.reason,
    this.interests = const [],
  });

  factory RankedPost.fromJson(Map<String, dynamic> json) => RankedPost(
    post: Post.fromJson(json),
    reason: json['reason'] is Map
        ? FeedReason.fromJson(Map<String, dynamic>.from(json['reason'] as Map))
        : null,
    interests: [
      if (json['interests'] is List)
        for (final x in json['interests'] as List)
          if (x is String) x,
    ],
  );

  final Post post;
  final FeedReason? reason;
  final List<String> interests;
}

/// Someone who helped most this week (Run 156, `API.md` 95).
class TopHelper {
  const TopHelper({
    required this.id,
    required this.name,
    required this.points,
    this.handle,
    this.avatarUrl,
    this.isMe = false,
  });

  factory TopHelper.fromJson(Map<String, dynamic> j) => TopHelper(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    handle: _strOrNull(j['handle']),
    avatarUrl: _strOrNull(j['avatar_url']),
    points: (j['points'] as num?)?.toInt() ?? 0,
    isMe: j['is_me'] == true,
  );

  final String id;
  final String name;
  final String? handle;
  final String? avatarUrl;
  final int points;
  final bool isMe;
}

/// What the feed talks about this week (Run 156, `API.md` 94).
class Trending {
  const Trending({this.phrases = const [], this.topics = const []});

  factory Trending.fromJson(Map<String, dynamic> json) => Trending(
    phrases: [
      for (final p in _maps(json['phrases']))
        if (p['text'] is String)
          (
            text: p['text'] as String,
            posts: (p['posts'] as num?)?.toInt() ?? 0,
          ),
    ],
    topics: [
      for (final t in _maps(json['topics']))
        if (t['id'] is String)
          (
            id: t['id'] as String,
            posts: (t['posts'] as num?)?.toInt() ?? 0,
            change: (t['change'] as num?)?.toDouble() ?? 1,
          ),
    ],
  );

  final List<({String text, int posts})> phrases;
  final List<({String id, int posts, double change})> topics;

  bool get isEmpty => phrases.isEmpty && topics.isEmpty;
}

class FeedSearchResult {
  const FeedSearchResult({required this.items, this.didYouMean});

  factory FeedSearchResult.fromJson(Map<String, dynamic> json) =>
      FeedSearchResult(
        items: _maps(json['items']).map(Post.fromJson).toList(),
        didYouMean: _strOrNull(json['did_you_mean']),
      );

  final List<Post> items;
  final String? didYouMean;
}

class TopicIdea {
  const TopicIdea({
    required this.id,
    required this.label,
    required this.icon,
    required this.score,
  });

  final String id;
  final String label;
  final String icon;
  final double score;
}

class TopicIdeas {
  const TopicIdeas({this.topic, this.interests = const []});

  factory TopicIdeas.fromJson(Map<String, dynamic> json) => TopicIdeas(
    topic: _strOrNull(json['topic']),
    interests: [
      for (final m in _maps(json['interests']))
        TopicIdea(
          id: _str(m['id']),
          label: _str(m['label']),
          icon: _str(m['icon']),
          score: m['score'] is num ? (m['score'] as num).toDouble() : 0,
        ),
    ],
  );

  /// The suggested post topic (one of the six question topics), or null.
  final String? topic;
  final List<TopicIdea> interests;
}

/// An existing question that looks like a draft (`API.md` 58).
class SimilarQuestion {
  const SimilarQuestion({
    required this.id,
    required this.title,
    required this.commentCount,
  });

  factory SimilarQuestion.fromJson(Map<String, dynamic> json) =>
      SimilarQuestion(
        id: _str(json['id']),
        title: _str(json['title']),
        commentCount: _int(json['comment_count']),
      );

  final String id;

  /// The question's title, or the start of its text when it has none.
  final String title;
  final int commentCount;
}

/// Someone else's profile with what you share (`API.md` 59).
class PersonProfile {
  const PersonProfile({
    required this.profile,
    this.handle,
    this.sharedGroups = 0,
    this.blockedByMe = false,
    this.premium = false,
    this.postCount = 0,
    this.pinnedPostId,
    this.helpfulPoints = 0,
    this.bestAnswers = 0,
  });

  factory PersonProfile.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map
        ? Map<String, dynamic>.from(json['user'] as Map)
        : const <String, dynamic>{};
    return PersonProfile(
      profile: Profile.fromJson(json),
      handle: _strOrNull(user['handle']),
      sharedGroups: _int(json['shared_groups']),
      blockedByMe: json['blocked_by_me'] == true,
      premium: json['premium'] == true,
      postCount: _int(json['post_count']),
      pinnedPostId: _strOrNull(json['pinned_post_id']),
      helpfulPoints: _int(json['helpful_points']),
      bestAnswers: _int(json['best_answers']),
    );
  }

  /// The post pinned to the top of the profile (Premium, Run 149).
  final String? pinnedPostId;

  /// Upvotes on their answers plus 5 per best answer (Run 156).
  final int helpfulPoints;
  final int bestAnswers;

  /// Premium member: the verified tick (`API.md` 84).
  final bool premium;
  final int postCount;

  final Profile profile;
  final String? handle;
  final int sharedGroups;

  /// You blocked them: only their name and an Unblock button are shown.
  final bool blockedByMe;
}

/// Why a question is reported (`API.md` 60).
enum ReportReason {
  spam('spam', 'Spam or ads'),
  harassment('harassment', 'Bullying or harassment'),
  hate('hate', 'Hate or discrimination'),
  selfHarm('self_harm', 'Self-harm or someone in danger'),
  misinformation('misinformation', 'False or misleading'),
  other('other', 'Something else');

  const ReportReason(this.id, this.label);

  final String id;
  final String label;
}

/// Why an account is reported (Run 149, `API.md` 86).
enum AccountReportReason {
  spam('spam', 'Spam, scams or fake offers'),
  harassment('harassment', 'Bullying or harassment'),
  hate('hate', 'Hate speech or discrimination'),
  fake('fake', 'Fake account or pretending to be someone'),
  harmful('harmful', 'Promoting drugs, weapons, betting or other harm'),
  other('other', 'Something else');

  const AccountReportReason(this.id, this.label);

  final String id;
  final String label;
}

/// Who liked a question (`API.md` 64).
class LikersPage {
  const LikersPage({required this.items, required this.total});

  factory LikersPage.fromJson(Map<String, dynamic> json) => LikersPage(
    items: [
      for (final x in _maps(json['items']))
        PersonResult.fromJson({...x, if (x['is_me'] == true) 'reason': 'You'}),
    ],
    total: _int(json['total']),
  );

  final List<PersonResult> items;

  /// All likes, including people hidden from you by a block.
  final int total;
}

/// One person in Find people (`API.md` 84).
class DiscoveredPerson {
  const DiscoveredPerson({
    required this.id,
    required this.name,
    this.handle,
    this.headline = '',
    this.avatarUrl,
    this.premium = false,
    this.branch,
    this.branchLabel,
    this.school,
    this.location = '',
    this.skills = const [],
    this.tech = const [],
    this.postCount = 0,
    this.reason,
    this.near = false,
  });

  factory DiscoveredPerson.fromJson(Map<String, dynamic> j) => DiscoveredPerson(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    handle: _strOrNull(j['handle']),
    headline: j['headline'] as String? ?? '',
    avatarUrl: _strOrNull(j['avatar_url']),
    premium: j['premium'] == true,
    branch: _strOrNull(j['branch']),
    branchLabel: _strOrNull(j['branch_label']),
    school: _strOrNull(j['school']),
    location: j['location'] as String? ?? '',
    skills: [
      if (j['skills'] is List)
        for (final x in j['skills'] as List)
          if (x is String) x,
    ],
    tech: [
      if (j['tech'] is List)
        for (final x in j['tech'] as List)
          if (x is String) x,
    ],
    postCount: (j['post_count'] as num?)?.toInt() ?? 0,
    reason: _strOrNull(j['reason']),
    near: j['near'] == true,
  );

  /// Lives in the caller's city (Run 148).
  final bool near;

  final String id;
  final String name;
  final String? handle;
  final String headline;
  final String? avatarUrl;
  final bool premium;
  final String? branch;
  final String? branchLabel;
  final String? school;
  final String location;
  final List<String> skills;
  final List<String> tech;
  final int postCount;
  final String? reason;
}

/// A Find people answer: the people plus the filter options.
class DiscoverResult {
  const DiscoverResult({
    required this.items,
    this.myBranch,
    this.myCity,
    this.branches = const [],
    this.tech = const [],
  });

  factory DiscoverResult.fromJson(Map<String, dynamic> j) {
    List<(String, String)> pairs(Object? v) => [
      if (v is List)
        for (final x in v)
          if (x is Map) ('${x['id']}', '${x['label']}'),
    ];
    return DiscoverResult(
      myBranch: _strOrNull(j['my_branch']),
      myCity: _strOrNull(j['my_city']),
      branches: pairs(j['branches']),
      tech: pairs(j['tech']),
      items: _maps(j['items']).map(DiscoveredPerson.fromJson).toList(),
    );
  }

  final List<DiscoveredPerson> items;
  final String? myBranch;

  /// The caller's city, for the "Near me" filter; null when unknown.
  final String? myCity;

  /// (id, label) choices for the filters.
  final List<(String, String)> branches;
  final List<(String, String)> tech;
}
