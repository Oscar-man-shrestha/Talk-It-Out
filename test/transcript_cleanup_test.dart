import 'package:flutter_test/flutter_test.dart';
import 'package:talk_it_out/core/voice/transcript_cleanup.dart';

void main() {
  test('spoken punctuation, fillers, repeats and capitals', () {
    expect(
      cleanTranscript(
        'um so i think the the login is broken comma can you check question mark',
      ),
      'So I think the login is broken, can you check?',
    );
    expect(
      cleanTranscript('first point full stop new line second point'),
      'First point.\nSecond point.',
    );
    expect(cleanTranscript("uh i'm stuck"), "I'm stuck.");
    expect(
      cleanTranscript('see github.com for the code'),
      'See github.com for the code.',
    );
  });

  test('leaves other scripts and finished sentences alone', () {
    expect(cleanTranscript('नमस्ते दोस्तों'), 'नमस्ते दोस्तों');
    expect(cleanTranscript('Is it done?'), 'Is it done?');
    expect(cleanTranscript('   '), '');
  });

  test('appending mid-sentence lowers the capital again', () {
    expect(appendSpoken('Hi all,', 'Please check.'), 'Hi all, please check.');
    expect(appendSpoken('Done.', 'Next one.'), 'Done. Next one.');
    expect(appendSpoken('Hi', "I'm here."), "Hi I'm here.");
    expect(appendSpoken('', 'Hello.'), 'Hello.');
  });
}
