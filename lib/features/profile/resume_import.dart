import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talk_it_out/app/repository_providers.dart';
import 'package:talk_it_out/core/assist/assist_repository.dart';
import 'package:talk_it_out/core/errors/repository_exception.dart';
import 'package:talk_it_out/core/strings/app_strings.dart';
import 'package:talk_it_out/core/ui/app_icons.dart';
import 'package:talk_it_out/core/ui/brand.dart';
import 'package:talk_it_out/features/profile/data/profile.dart';
import 'package:talk_it_out/features/profile/profile_state.dart'
    show userProfileProvider;

/// Resume to profile (Run 143): upload a PDF or Word resume, the server's
/// local model reads it, and the member ticks what to add. Nothing is saved
/// without their OK, existing entries are never overwritten silently, and
/// the file is not kept.
const _maxResumeBytes = 5 * 1024 * 1024;

/// The entry tile on the profile.
class ResumeImportTile extends ConsumerWidget {
  const ResumeImportTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: Brand.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Brand.border),
      ),
      child: ListTile(
        key: const ValueKey('resume-import'),
        onTap: () => importResume(context, ref),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Brand.accent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            PhosphorIconsRegular.sparkle,
            size: 18,
            color: Brand.onAccent,
          ),
        ),
        title: const Text(
          AppStrings.resumeTitle,
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: const Text(
          AppStrings.resumeSubtitle,
          style: TextStyle(fontSize: 12.5),
        ),
        trailing: const Icon(PhosphorIconsRegular.caretRight, size: 14),
      ),
    );
  }
}

Future<void> importResume(BuildContext context, WidgetRef ref) async {
  // ref kept for the call site; providers are read from the context.
  final messenger = ScaffoldMessenger.of(context);
  List<PlatformFile> picked;
  try {
    picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'docx'],
    );
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(content: Text(AppStrings.resumePickFailed)),
    );
    return;
  }
  if (picked.isEmpty || !context.mounted) return;
  final file = picked.first;
  final bytes = await file.readAsBytes();
  if (bytes.length > _maxResumeBytes) {
    messenger.showSnackBar(
      const SnackBar(content: Text(AppStrings.resumeTooBig)),
    );
    return;
  }
  if (!context.mounted) return;
  await reviewResume(context, bytes: bytes, filename: file.name);
}

/// Reads [bytes] on the server and lets the member pick what to add.
Future<void> reviewResume(
  BuildContext context, {
  required Uint8List bytes,
  required String filename,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context);
  final suggestions = await showDialog<ResumeSuggestions>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _Reading(bytes: bytes, filename: filename),
  );
  if (suggestions == null || !context.mounted) return;
  if (suggestions.isEmpty) {
    messenger.showSnackBar(
      const SnackBar(content: Text(AppStrings.resumeNothingFound)),
    );
    return;
  }
  final profile = await container
      .read(profileRepositoryProvider)
      .getMyProfile();
  if (!context.mounted) return;
  final added = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Brand.card,
    builder: (_) => _Review(suggestions: suggestions, profile: profile),
  );
  if (added != null && added > 0) {
    await container.read(userProfileProvider.notifier).reload();
    messenger.showSnackBar(
      SnackBar(content: Text(AppStrings.resumeAdded(added))),
    );
  }
}

/// "Reading your resume…" while the server works (up to about a minute).
class _Reading extends ConsumerStatefulWidget {
  const _Reading({required this.bytes, required this.filename});
  final Uint8List bytes;
  final String filename;

  @override
  ConsumerState<_Reading> createState() => _ReadingState();
}

class _ReadingState extends ConsumerState<_Reading> {
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final result = await ref
          .read(assistRepositoryProvider)
          .readResume(widget.bytes, filename: widget.filename);
      if (mounted) Navigator.of(context).pop(result);
    } on RepositoryException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = AppStrings.errorGeneric);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey('resume-reading'),
      backgroundColor: Brand.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          if (_error == null) ...[
            const SizedBox(
              width: 44,
              height: 44,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 18),
            const Text(
              AppStrings.resumeReading,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              AppStrings.resumeReadingHint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: Brand.inkSoft),
            ),
          ] else ...[
            Icon(PhosphorIconsRegular.info, size: 32, color: Brand.inkSoft),
            const SizedBox(height: 12),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_error == null ? AppStrings.cancel : 'Close'),
        ),
      ],
    );
  }
}

/// Everything found, each item ticked; the member chooses what to add.
class _Review extends ConsumerStatefulWidget {
  const _Review({required this.suggestions, required this.profile});
  final ResumeSuggestions suggestions;
  final Profile profile;

  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  late bool _headline;
  late bool _bio;
  late bool _location;
  late final Set<String> _skills;
  late final List<bool> _experiences;
  late final List<bool> _educations;
  var _saving = false;
  String? _error;

  ResumeSuggestions get s => widget.suggestions;
  Profile get p => widget.profile;

  bool _hasExperience(ResumeExperience e) => p.experiences.any(
    (x) =>
        x.title.toLowerCase() == e.title.toLowerCase() &&
        x.company.toLowerCase() == e.company.toLowerCase(),
  );

  bool _hasEducation(ResumeEducation e) =>
      p.educations.any((x) => x.school.toLowerCase() == e.school.toLowerCase());

  @override
  void initState() {
    super.initState();
    // Fill what is empty; never replace something already there unless
    // the member ticks it.
    _headline = s.headline.isNotEmpty && p.headline.isEmpty;
    _bio = s.bio.isNotEmpty && p.bio.isEmpty;
    _location = s.location.isNotEmpty && p.location.isEmpty;
    final have = p.skills.map((e) => e.toLowerCase()).toSet();
    _skills = {
      for (final skill in s.skills)
        if (!have.contains(skill.toLowerCase())) skill,
    };
    _experiences = [for (final e in s.experiences) !_hasExperience(e)];
    _educations = [for (final e in s.educations) !_hasEducation(e)];
  }

  int get _count =>
      (_headline ? 1 : 0) +
      (_bio ? 1 : 0) +
      (_location ? 1 : 0) +
      _skills.length +
      _experiences.where((x) => x).length +
      _educations.where((x) => x).length;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(profileRepositoryProvider);
    try {
      if (_headline || _bio || _location) {
        await repo.updateDetails(
          ProfileDetails(
            name: p.name,
            headline: _headline ? s.headline : p.headline,
            bio: _bio ? s.bio : p.bio,
            location: _location ? s.location : p.location,
            website: p.website,
            githubHandle: p.githubHandle,
            linkedinUrl: p.linkedinUrl,
          ),
        );
      }
      if (_skills.isNotEmpty) {
        await repo.updateSkills([...p.skills, ..._skills].take(50).toList());
      }
      for (final (i, e) in s.experiences.indexed) {
        if (!_experiences[i]) continue;
        await repo.addExperience(
          ProfileExperience(
            id: '',
            title: e.title,
            company: e.company,
            location: e.location,
            startDate: e.startDate,
            endDate: e.isCurrent ? null : e.endDate,
            isCurrent: e.isCurrent,
            description: e.description,
          ),
        );
      }
      for (final (i, e) in s.educations.indexed) {
        if (!_educations[i]) continue;
        await repo.addEducation(
          ProfileEducation(
            id: '',
            school: e.school,
            degree: e.degree,
            fieldOfStudy: e.fieldOfStudy,
            startYear: e.startYear,
            endYear: e.endYear,
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(_count);
    } on RepositoryException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  String _range(DateTime start, DateTime? end, bool current) {
    const m = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    String d(DateTime t) => '${m[t.month - 1]} ${t.year}';
    return '${d(start)} – ${current ? 'Present' : (end == null ? '' : d(end))}';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Column(
          key: const ValueKey('resume-review'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                AppStrings.resumeReviewTitle,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                AppStrings.resumeReviewBody,
                style: TextStyle(fontSize: 13.5, color: Brand.inkSoft),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                children: [
                  if (s.headline.isNotEmpty)
                    _Check(
                      title: 'Headline',
                      value: s.headline,
                      note: p.headline.isEmpty
                          ? null
                          : 'Replaces "${p.headline}"',
                      checked: _headline,
                      onChanged: (v) => setState(() => _headline = v),
                    ),
                  if (s.location.isNotEmpty)
                    _Check(
                      title: 'Location',
                      value: s.location,
                      note: p.location.isEmpty
                          ? null
                          : 'Replaces "${p.location}"',
                      checked: _location,
                      onChanged: (v) => setState(() => _location = v),
                    ),
                  if (s.bio.isNotEmpty)
                    _Check(
                      title: 'About',
                      value: s.bio,
                      note: p.bio.isEmpty ? null : 'Replaces your About text',
                      checked: _bio,
                      onChanged: (v) => setState(() => _bio = v),
                    ),
                  if (s.skills.isNotEmpty) ...[
                    const _Heading('Skills'),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final skill in s.skills)
                            FilterChip(
                              key: ValueKey('resume-skill-$skill'),
                              label: Text(skill),
                              selected: _skills.contains(skill),
                              showCheckmark: true,
                              // Readable both ways: a soft fill with dark
                              // text when ticked, white when not.
                              selectedColor: Brand.muted,
                              backgroundColor: Brand.card,
                              checkmarkColor: Brand.ink,
                              labelStyle: TextStyle(
                                color: Brand.ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              side: BorderSide(color: Brand.border),
                              shape: const StadiumBorder(),
                              onSelected:
                                  p.skills.any(
                                    (x) =>
                                        x.toLowerCase() == skill.toLowerCase(),
                                  )
                                  ? null
                                  : (on) => setState(
                                      () => on
                                          ? _skills.add(skill)
                                          : _skills.remove(skill),
                                    ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (s.experiences.isNotEmpty) ...[
                    const _Heading('Experience'),
                    for (final (i, e) in s.experiences.indexed)
                      _Check(
                        title: '${e.title} · ${e.company}',
                        value: _range(e.startDate, e.endDate, e.isCurrent),
                        note: _hasExperience(e)
                            ? 'Already on your profile'
                            : null,
                        checked: _experiences[i],
                        onChanged: _hasExperience(e)
                            ? null
                            : (v) => setState(() => _experiences[i] = v),
                      ),
                  ],
                  if (s.educations.isNotEmpty) ...[
                    const _Heading('Education'),
                    for (final (i, e) in s.educations.indexed)
                      _Check(
                        title: e.school,
                        value: [
                          e.degree,
                          e.fieldOfStudy,
                          if (e.startYear != null || e.endYear != null)
                            '${e.startYear ?? ''}–${e.endYear ?? ''}',
                        ].where((x) => x.isNotEmpty).join(' · '),
                        note: _hasEducation(e)
                            ? 'Already on your profile'
                            : null,
                        checked: _educations[i],
                        onChanged: _hasEducation(e)
                            ? null
                            : (v) => setState(() => _educations[i] = v),
                      ),
                  ],
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFB91C1C)),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: FilledButton(
                key: const ValueKey('resume-apply'),
                onPressed: _saving || _count == 0 ? null : _save,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: _saving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Brand.onAccent,
                        ),
                      )
                    : Text(AppStrings.resumeApply(_count)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
  );
}

class _Check extends StatelessWidget {
  const _Check({
    required this.title,
    required this.value,
    required this.checked,
    required this.onChanged,
    this.note,
  });

  final String title;
  final String value;
  final String? note;
  final bool checked;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      value: checked,
      onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (value.isNotEmpty) Text(value),
          if (note != null)
            Text(note!, style: TextStyle(fontSize: 12, color: Brand.inkFaint)),
        ],
      ),
    );
  }
}
