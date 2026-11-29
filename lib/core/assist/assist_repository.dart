import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:talk_it_out/core/api/api_guard.dart';
import 'package:talk_it_out/core/api/endpoints.dart';
import 'package:talk_it_out/core/mock/mock_controls.dart';
import 'package:talk_it_out/core/mock/run_mock.dart';

/// Voice typing and resume reading (API.md 81). Both run on the server's
/// local assist service (Whisper for speech, the local model for resumes);
/// nothing is stored, and a resume only ever becomes suggestions.

/// What the speech model heard.
typedef Transcript = ({String text, String? language});

class ResumeExperience {
  const ResumeExperience({
    required this.title,
    required this.company,
    required this.startDate,
    this.location = '',
    this.endDate,
    this.isCurrent = false,
    this.description = '',
  });

  factory ResumeExperience.fromJson(Map<String, dynamic> j) => ResumeExperience(
    title: j['title'] as String? ?? '',
    company: j['company'] as String? ?? '',
    location: j['location'] as String? ?? '',
    startDate:
        DateTime.tryParse(j['start_date'] as String? ?? '') ?? DateTime(2000),
    endDate: DateTime.tryParse(j['end_date'] as String? ?? ''),
    isCurrent: j['is_current'] == true,
    description: j['description'] as String? ?? '',
  );

  final String title;
  final String company;
  final String location;
  final DateTime startDate;
  final DateTime? endDate;
  final bool isCurrent;
  final String description;
}

class ResumeEducation {
  const ResumeEducation({
    required this.school,
    this.degree = '',
    this.fieldOfStudy = '',
    this.startYear,
    this.endYear,
  });

  factory ResumeEducation.fromJson(Map<String, dynamic> j) => ResumeEducation(
    school: j['school'] as String? ?? '',
    degree: j['degree'] as String? ?? '',
    fieldOfStudy: j['field_of_study'] as String? ?? '',
    startYear: (j['start_year'] as num?)?.toInt(),
    endYear: (j['end_year'] as num?)?.toInt(),
  );

  final String school;
  final String degree;
  final String fieldOfStudy;
  final int? startYear;
  final int? endYear;
}

/// What the resume reader found; the member picks what to keep.
class ResumeSuggestions {
  const ResumeSuggestions({
    this.headline = '',
    this.bio = '',
    this.location = '',
    this.skills = const [],
    this.experiences = const [],
    this.educations = const [],
  });

  factory ResumeSuggestions.fromJson(Map<String, dynamic> j) =>
      ResumeSuggestions(
        headline: j['headline'] as String? ?? '',
        bio: j['bio'] as String? ?? '',
        location: j['location'] as String? ?? '',
        skills: (j['skills'] is List ? j['skills'] as List : const [])
            .whereType<String>()
            .toList(),
        experiences:
            (j['experiences'] is List ? j['experiences'] as List : const [])
                .map((e) => ResumeExperience.fromJson(asJsonMap(e)))
                .where((e) => e.title.isNotEmpty && e.company.isNotEmpty)
                .toList(),
        educations:
            (j['educations'] is List ? j['educations'] as List : const [])
                .map((e) => ResumeEducation.fromJson(asJsonMap(e)))
                .where((e) => e.school.isNotEmpty)
                .toList(),
      );

  final String headline;
  final String bio;
  final String location;
  final List<String> skills;
  final List<ResumeExperience> experiences;
  final List<ResumeEducation> educations;

  bool get isEmpty =>
      headline.isEmpty &&
      bio.isEmpty &&
      location.isEmpty &&
      skills.isEmpty &&
      experiences.isEmpty &&
      educations.isEmpty;
}

abstract class AssistRepository {
  /// [language]: 'en', 'hi', … or null for automatic. [hints]: languages
  /// this person used before, most recent first (Run 154); they help the
  /// server tell close languages apart (Kannada and Tamil, Hindi and
  /// Marathi). The returned language is the one it wrote in.
  Future<Transcript> transcribe(
    Uint8List audio, {
    required String filename,
    String? language,
    List<String> hints = const [],
  });

  Future<ResumeSuggestions> readResume(
    Uint8List file, {
    required String filename,
  });
}

class ApiAssistRepository implements AssistRepository {
  ApiAssistRepository(this._dio);

  final Dio _dio;

  @override
  Future<Transcript> transcribe(
    Uint8List audio, {
    required String filename,
    String? language,
    List<String> hints = const [],
  }) => guardApi(() async {
    final response = await _dio.post(
      Endpoints.myTranscribe,
      queryParameters: {
        'language': language ?? 'auto',
        if (hints.isNotEmpty) 'hints': hints.take(3).join(','),
      },
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(audio, filename: filename),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 130)),
    );
    final json = asJsonMap(response.data);
    return (
      text: (json['text'] as String? ?? '').trim(),
      language: json['language'] as String?,
    );
  });

  @override
  Future<ResumeSuggestions> readResume(
    Uint8List file, {
    required String filename,
  }) => guardApi(() async {
    final response = await _dio.post(
      Endpoints.myResume,
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(file, filename: filename),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 260)),
    );
    return ResumeSuggestions.fromJson(asJsonMap(response.data));
  });
}

/// The demo has no speech or resume model; it returns sample results.
class MockAssistRepository implements AssistRepository {
  MockAssistRepository(this._controls);

  final MockControls _controls;

  @override
  Future<Transcript> transcribe(
    Uint8List audio, {
    required String filename,
    String? language,
    List<String> hints = const [],
  }) => runMock(
    _controls,
    () => (
      text:
          'Could we move the review to Thursday and share the checklist first?',
      language: language ?? 'en',
    ),
  );

  @override
  Future<ResumeSuggestions> readResume(
    Uint8List file, {
    required String filename,
  }) => runMock(
    _controls,
    () => ResumeSuggestions(
      headline: 'Product Manager at Acme Analytics',
      bio: 'I lead product work on analytics dashboards and like turning messy feedback into clear plans.',
      location: 'Bengaluru, India',
      skills: const ['SQL', 'Python', 'Figma', 'Roadmapping'],
      experiences: [
        ResumeExperience(
          title: 'Product Manager',
          company: 'Acme Analytics',
          location: 'Bengaluru',
          startDate: DateTime(2021, 3),
          isCurrent: true,
          description: 'Led the dashboard redesign.',
        ),
        ResumeExperience(
          title: 'Business Analyst',
          company: 'Zeta Corp',
          startDate: DateTime(2018),
          endDate: DateTime(2021, 2),
        ),
      ],
      educations: const [
        ResumeEducation(
          school: 'IIT Madras',
          degree: 'B.Tech',
          fieldOfStudy: 'Computer Science',
          startYear: 2014,
          endYear: 2018,
        ),
      ],
    ),
  );
}
