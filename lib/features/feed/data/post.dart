import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:talk_it_out/core/models/json_readers.dart';
import 'package:talk_it_out/features/feed/data/author.dart';

part 'post.freezed.dart';
part 'post.g.dart';

@freezed
abstract class Post with _$Post {
  const factory Post({
    required String id,
    required Author author,

    /// Question title (`API.md` 42); null for posts made without one.
    String? title,

    /// One of [PostTopic] ids, or null.
    String? topic,

    /// The author's own topic when [topic] is "other" (Run 149).
    String? topicLabel,

    /// What the post is for (`API.md` 82): discussion, doubt, help, collab
    /// or work. Unknown values show as a discussion.
    @Default('discussion') String kind,
    required String content,
    required bool nsfwFlag,
    @JsonKey(fromJson: flagsFromJson)
    @Default(<String, dynamic>{})
    Map<String, dynamic> otherFlags,
    required int reactionCount,
    String? myReaction,
    required int commentCount,
    required DateTime createdAt,

    /// The answer the asker marked as best (`API.md` 65).
    String? bestCommentId,

    /// Set when the author edited the question.
    DateTime? editedAt,

    /// Whether you get notified of new answers (`API.md` 66).
    @Default(false) bool following,
  }) = _Post;

  factory Post.fromJson(Map<String, dynamic> json) => _$PostFromJson(json);
}
