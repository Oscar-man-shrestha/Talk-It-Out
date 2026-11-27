import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';

/// Post labels (Run 145, `API.md` 82): what a public post is for, so
/// students can find doubts to answer, people to help, projects to join
/// and work to apply for.
class PostKind {
  const PostKind(
    this.id,
    this.label,
    this.plural,
    this.icon,
    this.color,
    this.tint,
  );

  final String id;
  final String label;

  /// For the filter chips ("Doubts").
  final String plural;
  final IconData icon;
  final Color color;
  final Color tint;

  static final discussion = PostKind(
    'discussion',
    'Discussion',
    'Discussions',
    PhosphorIconsRegular.chatsCircle,
    Color(0xFF52525B),
    Brand.muted,
  );
  static const doubt = PostKind(
    'doubt',
    'Doubt',
    'Doubts',
    PhosphorIconsRegular.question,
    Color(0xFF7A4B00),
    Color(0xFFFEF3C7),
  );
  static const help = PostKind(
    'help',
    'Help',
    'Help',
    PhosphorIconsRegular.lifebuoy,
    Color(0xFF9F1239),
    Color(0xFFFFE4E6),
  );
  static const collab = PostKind(
    'collab',
    'Collab',
    'Collabs',
    PhosphorIconsRegular.handshake,
    Color(0xFF7C3A6B),
    Color(0xFFF6E4EF),
  );
  static const work = PostKind(
    'work',
    'Work',
    'Work',
    PhosphorIconsRegular.briefcase,
    Color(0xFF166534),
    Color(0xFFDCFCE7),
  );

  // Run 149: more labels, and "Other".
  static const resource = PostKind(
    'resource',
    'Resource',
    'Resources',
    PhosphorIconsRegular.books,
    Color(0xFF0E7490),
    Color(0xFFCFFAFE),
  );
  static const feedback = PostKind(
    'feedback',
    'Feedback',
    'Feedback',
    PhosphorIconsRegular.chatCenteredText,
    Color(0xFF6D28D9),
    Color(0xFFEDE9FE),
  );
  static const event = PostKind(
    'event',
    'Event',
    'Events',
    PhosphorIconsRegular.calendarDots,
    Color(0xFFC2410C),
    Color(0xFFFFEDD5),
  );
  static const idea = PostKind(
    'idea',
    'Idea',
    'Ideas',
    PhosphorIconsRegular.lightbulb,
    Color(0xFFA16207),
    Color(0xFFFEF9C3),
  );
  static final other = PostKind(
    'other',
    'Other',
    'Other',
    PhosphorIconsRegular.dotsThreeCircle,
    Color(0xFF52525B),
    Brand.muted,
  );

  static final all = [
    doubt,
    help,
    collab,
    work,
    resource,
    feedback,
    event,
    idea,
    discussion,
    other,
  ];

  static PostKind of(String? id) =>
      all.firstWhere((k) => k.id == id, orElse: () => discussion);
}

/// A small coloured label pill for a post.
class PostKindPill extends StatelessWidget {
  const PostKindPill(this.kind, {super.key});

  final PostKind kind;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: kind.tint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(kind.icon, size: 12, color: kind.color),
          const SizedBox(width: 4),
          Text(
            kind.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kind.color,
            ),
          ),
        ],
      ),
    );
  }
}
