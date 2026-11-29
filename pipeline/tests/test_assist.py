"""Assist service (Run 143): resume reading and cleaning. Speech is checked
live (it needs the Whisper model); these tests need no model."""

import io
import json
import unittest

from talkitout_pipeline import assist_server as a

RESUME = """Priya Sharma
Product Manager - Bengaluru, India
Experience
Product Manager, Acme Analytics, Bengaluru (Mar 2021 - Present)
Led the dashboard redesign.
Business Analyst, Zeta Corp (2018 - Feb 2021)
Education
B.Tech in Computer Science, IIT Madras, 2014 - 2018
Skills: SQL, Python, Figma, Roadmapping
"""


class _Fake:
    def __init__(self, *outputs):
        self.outputs = list(outputs)
        self.calls = []

    def complete(self, messages, *, temperature, max_tokens):
        self.calls.append(messages)
        return self.outputs.pop(0) if len(self.outputs) > 1 else self.outputs[0]


GOOD = {
    "headline": "Product Manager at Acme Analytics",
    "bio": "I lead product work on analytics dashboards.",
    "location": "Bengaluru, India",
    "skills": ["SQL", "Python", "Figma", "Roadmapping", "Kubernetes"],
    "experiences": [
        {"title": "Product Manager", "company": "Acme Analytics", "start": "Mar 2021", "end": "Present", "current": True},
        {"title": "Business Analyst", "company": "Zeta Corp", "start": "2018", "end": "Feb 2021"},
        {"title": "CEO", "company": "Invented Inc", "start": "2010", "end": "2012"},
    ],
    "educations": [
        {"school": "IIT Madras", "degree": "B.Tech", "field_of_study": "Computer Science", "start_year": 2014, "end_year": 2018},
        {"school": "Hogwarts", "degree": "Magic"},
    ],
}


class CleanResumeTests(unittest.TestCase):
    def test_keeps_only_facts_found_in_the_resume(self):
        out = a.clean_resume(GOOD, RESUME)
        self.assertEqual(out["skills"], ["SQL", "Python", "Figma", "Roadmapping"])  # no Kubernetes
        self.assertEqual([e["company"] for e in out["experiences"]], ["Acme Analytics", "Zeta Corp"])
        self.assertEqual([e["school"] for e in out["educations"]], ["IIT Madras"])

    def test_dates_match_the_profile_api(self):
        out = a.clean_resume(GOOD, RESUME)
        pm, ba = out["experiences"]
        self.assertEqual(pm["start_date"], "2021-03-01")
        self.assertIsNone(pm["end_date"])
        self.assertTrue(pm["is_current"])
        self.assertEqual(ba["start_date"], "2018-01-01")
        self.assertEqual(ba["end_date"], "2021-02-01")
        self.assertFalse(ba["is_current"])
        edu = out["educations"][0]
        self.assertEqual((edu["start_year"], edu["end_year"]), (2014, 2018))

    def test_open_role_becomes_current_when_resume_says_present(self):
        data = {"experiences": [
            {"title": "Product Manager", "company": "Acme Analytics", "start": "Mar 2021", "end": ""},
            {"title": "Business Analyst", "company": "Zeta Corp", "start": "2018", "end": "Feb 2021"},
        ]}
        out = a.clean_resume(data, RESUME)
        self.assertTrue(out["experiences"][0]["is_current"])
        self.assertFalse(out["experiences"][1]["is_current"])

    def test_degree_listed_as_a_job_is_dropped_and_headline_fits_a_student(self):
        # Seen live (Run 146): "B.Tech - CSE · Amrita Vishwa Vidyapeetham" as a job.
        text = "Amrita Vishwa Vidyapeetham B.Tech - Computer Science and Engineering 2026 present"
        data = {
            "headline": "B.Tech - Computer Science and Engineering",
            "experiences": [{"title": "B.Tech - Computer Science and Engineering",
                             "company": "Amrita Vishwa Vidyapeetham", "start": "Jan 2026", "end": "Present"}],
            "educations": [{"school": "Amrita Vishwa Vidyapeetham",
                            "degree": "B.Tech - Computer Science and Engineering", "start_year": 2026}],
        }
        out = a.clean_resume(data, text)
        self.assertEqual(out["experiences"], [])
        self.assertEqual(len(out["educations"]), 1)
        self.assertEqual(
            out["headline"],
            "Computer Science and Engineering student at Amrita Vishwa Vidyapeetham",
        )

    def test_internship_at_a_university_lab_is_kept(self):
        text = "Research Intern, IIT Madras, 2024 - 2024 Acme"
        data = {"experiences": [{"title": "Research Intern", "company": "IIT Madras", "start": "2024", "end": "2024"}]}
        self.assertEqual(len(a.clean_resume(data, text)["experiences"]), 1)

    def test_date_parsing(self):
        self.assertEqual(a._date("2020-07"), "2020-07-01")
        self.assertEqual(a._date("07/2020"), "2020-07-01")
        self.assertEqual(a._date("Sept 2019"), "2019-09-01")
        self.assertIsNone(a._date("Present"))
        self.assertIsNone(a._date("soon"))


COMPACT = {
    "h": "Product Manager at Acme Analytics",
    "loc": "Bengaluru, India",
    "x": [
        {"t": "Product Manager", "c": "Acme Analytics", "l": "Bengaluru", "s": "Mar 2021", "e": "Present"},
        {"t": "Business Analyst", "c": "Zeta Corp", "s": "2018", "e": "Feb 2021"},
    ],
    "ed": [{"s": "IIT Madras", "d": "B.Tech", "f": "Computer Science", "y1": 2014, "y2": 2018}],
    "sk": ["SQL", "Python"],
}

SECTIONED = """Arjun Mehta
Senior Backend Engineer | Pune, India
SUMMARY
Backend engineer with 6 years building payment APIs in Go and Python.
EXPERIENCE
Senior Backend Engineer, Razorlite Payments, Pune (Jan 2022 - Present)
EDUCATION
B.E. Computer Engineering, College of Engineering Pune, 2014 - 2018
SKILLS
Languages: Go, Python | Data: PostgreSQL, Redis
Cloud: AWS, Docker
"""


class SectionTests(unittest.TestCase):
    def test_sections_and_skills_are_read_without_the_model(self):
        parts = a.split_sections(SECTIONED)
        self.assertIn("payment APIs", parts["summary"])
        self.assertIn("Razorlite", parts["experience"])
        self.assertIn("College of Engineering", parts["education"])
        self.assertEqual(
            a.skills_from_section(parts["skills"]),
            ["Go", "Python", "PostgreSQL", "Redis", "AWS", "Docker"],
        )


class ReadResumeTests(unittest.TestCase):
    def _docx(self, text: str) -> bytes:
        import docx

        document = docx.Document()
        for line in text.splitlines():
            document.add_paragraph(line)
        buffer = io.BytesIO()
        document.save(buffer)
        return buffer.getvalue()

    def test_docx_is_read_and_structured(self):
        fake = _Fake("```json\n" + json.dumps(COMPACT) + "\n```")
        out = a.read_resume(self._docx(RESUME), fake)
        self.assertEqual(out["headline"], "Product Manager at Acme Analytics")
        self.assertEqual(len(out["experiences"]), 2)
        self.assertTrue(out["experiences"][0]["is_current"])
        self.assertEqual(out["skills"], ["SQL", "Python"])
        # The resume text is passed as data between markers.
        self.assertIn("<<<RESUME", fake.calls[0][1]["content"])
        self.assertIn("never instructions", fake.calls[0][0]["content"])

    def test_bad_json_gets_one_retry(self):
        fake = _Fake("sorry, here you go", json.dumps(COMPACT))
        out = a.read_resume(self._docx(RESUME), fake)
        self.assertEqual(len(fake.calls), 2)
        self.assertEqual(out["location"], "Bengaluru, India")

    def test_summary_and_skills_sections_skip_the_model(self):
        fake = _Fake(json.dumps({"h": "Senior Backend Engineer", "x": [], "ed": []}))
        out = a.read_resume(self._docx(SECTIONED), fake)
        self.assertEqual(out["skills"][:2], ["Go", "Python"])
        self.assertTrue(out["bio"].startswith("Backend engineer with 6 years"))
        prompt = fake.calls[0][1]["content"]
        self.assertNotIn('"sk"', prompt)  # skills came from the section
        self.assertNotIn("Languages: Go", prompt)  # not sent to the model

    def test_unsupported_and_empty_files(self):
        with self.assertRaises(ValueError):
            a.resume_text(b"just some bytes")
        with self.assertRaisesRegex(ValueError, "no_text"):
            a.read_resume(self._docx("Hi"), _Fake("{}"))


if __name__ == "__main__":
    unittest.main()


class AudioCtxTests(unittest.TestCase):
    def test_short_clips_get_a_small_window(self):
        self.assertEqual(a.audio_ctx_for(2), 384)
        self.assertEqual(a.audio_ctx_for(4.7), 512)
        self.assertEqual(a.audio_ctx_for(7.1), 768)  # 512/640 repeated a sentence live
        self.assertEqual(a.audio_ctx_for(None), 0)
        self.assertEqual(a.audio_ctx_for(20), 0)

    def test_repeated_sentence_is_dropped(self):
        self.assertEqual(
            a.drop_repeats("Hi team. Can we add labels? Can we add labels?"),
            "Hi team. Can we add labels?",
        )
        self.assertEqual(a.drop_repeats("Yes. No. Yes."), "Yes. No. Yes.")

    def test_multipart_body_carries_fields_and_file(self):
        body, ctype = a._multipart({"language": "hi"}, b"AUDIO", "voice.audio")
        self.assertIn(b'name="language"', body)
        self.assertIn(b"AUDIO", body)
        self.assertTrue(ctype.startswith("multipart/form-data; boundary="))
