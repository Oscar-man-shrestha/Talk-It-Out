import 'package:flutter/material.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';

/// The fixed feed topics (`API.md` 42). [id] is what the API stores.
class PostTopic {
  const PostTopic(this.id, this.label, this.icon, this.keywords);

  final String id;
  final String label;
  final IconData icon;

  /// Used only for older posts that have no topic.
  final List<String> keywords;

  static const all = <PostTopic>[
    PostTopic(
      'workplace_policy',
      'Workplace Policy',
      PhosphorIconsRegular.scales,
      ['policy', 'workplace', 'remote'],
    ),
    PostTopic(
      'engineering',
      'Engineering & Tech',
      PhosphorIconsRegular.terminalWindow,
      ['engineer', 'tech', 'dashboard', 'estimate', 'nlp'],
    ),
    PostTopic(
      'leadership',
      'Leadership & Exec',
      PhosphorIconsRegular.usersFour,
      ['lead', 'exec'],
    ),
    PostTopic(
      'compensation',
      'Compensation & Equity',
      PhosphorIconsRegular.coins,
      ['pay', 'equity', 'compensation'],
    ),
    PostTopic(
      'safety',
      'Psychological Safety',
      PhosphorIconsRegular.firstAidKit,
      ['safety', 'retro', 'psych'],
    ),
    PostTopic('culture', 'Ethics & Culture', PhosphorIconsRegular.usersThree, [
      'ethic',
      'culture',
      'offsite',
    ]),
    // Run 149: topics students asked for, and "Other" in your own words.
    PostTopic('career', 'Career & Placements', PhosphorIconsRegular.briefcase, [
      'career',
      'job',
      'intern',
      'placement',
    ]),
    PostTopic('academics', 'Academics & Exams', PhosphorIconsRegular.bookOpen, [
      'exam',
      'semester',
      'syllabus',
    ]),
    PostTopic('projects', 'Projects & Hackathons', PhosphorIconsRegular.code, [
      'project',
      'hackathon',
      'github',
    ]),
    PostTopic('ai_ml', 'AI & ML', PhosphorIconsRegular.brain, [
      'machine learning',
      'deep learning',
      'llm',
    ]),
    PostTopic('startups', 'Startups', PhosphorIconsRegular.rocketLaunch, [
      'startup',
      'founder',
      'funding',
    ]),
    PostTopic('design', 'Design', PhosphorIconsRegular.palette, [
      'design',
      'figma',
    ]),
    PostTopic('campus', 'Campus Life', PhosphorIconsRegular.buildings, [
      'campus',
      'hostel',
      'fest',
    ]),
    PostTopic('wellbeing', 'Wellbeing', PhosphorIconsRegular.heart, [
      'stress',
      'anxiety',
      'burnout',
    ]),
    PostTopic('other', 'Other', PhosphorIconsRegular.dotsThreeCircle, []),
  ];

  /// The label to show for a post: its own words when the topic is Other.
  static String? labelFor(String? id, String? custom) {
    if (id == 'other') {
      return (custom == null || custom.trim().isEmpty)
          ? 'Other'
          : custom.trim();
    }
    return byId(id)?.label;
  }

  static PostTopic? byId(String? id) {
    for (final topic in all) {
      if (topic.id == id) return topic;
    }
    return null;
  }
}
