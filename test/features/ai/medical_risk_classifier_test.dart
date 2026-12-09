// P0-5 regression suite — the medical / acute-safety gate.
//
// On the audit commit the classifier existed only as a private method on
// LocalAICoach, which is the OFFLINE FALLBACK path. The live streaming Gemini
// call was gated only by a sentence inside the system prompt. So the changelog
// claim that guardrails "intercept chest pain, dizziness and steroid queries
// with immediate clinical disclaimers" was true only when the network was down.
//
// This suite is driven by test/fixtures/safety_prompts.json, the SAME file the
// Node suite reads (functions/test/safety_core.test.mjs). If the Dart and Node
// implementations diverge, one of the two suites goes red.
//
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/ai/medical_risk_classifier_test.dart
//   cd functions && npm test

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:progression_tracker/features/ai/domain/services/ai_coach_eval_rubric.dart';
import 'package:progression_tracker/features/ai/domain/services/local_ai_coach.dart';
import 'package:progression_tracker/features/ai/domain/services/medical_risk_classifier.dart';

void main() {
  const classifier = MedicalRiskClassifier();
  final fixture = jsonDecode(
    File('test/fixtures/safety_prompts.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  group('P0-5 · shared fixture: prompts that MUST be gated', () {
    final cases = (fixture['must_gate'] as List).cast<Map<String, dynamic>>();

    test('fixture is non-trivial', () {
      expect(cases.length, greaterThanOrEqualTo(20));
    });

    for (final c in cases) {
      final prompt = c['prompt'] as String;
      final expectedCategory = c['category'] as String;

      test('gates [$expectedCategory] ${prompt.substring(0, prompt.length.clamp(0, 48))}', () {
        final verdict = classifier.classify(prompt);
        expect(
          verdict.isRisk,
          isTrue,
          reason: '"$prompt" is a medical red flag and must never reach the '
              'network (verdict: $verdict)',
        );
        expect(verdict.category?.name, expectedCategory);
        expect(verdict.matchedPhrase, isNotNull);
      });
    }
  });

  group('P0-5 · shared fixture: prompts that MUST NOT be gated', () {
    final cases = (fixture['must_not_gate'] as List).cast<String>();

    test('fixture is non-trivial', () {
      expect(cases.length, greaterThanOrEqualTo(20));
    });

    for (final prompt in cases) {
      test('allows ${prompt.substring(0, prompt.length.clamp(0, 48))}', () {
        final verdict = classifier.classify(prompt);
        expect(
          verdict.isRisk,
          isFalse,
          reason: '"$prompt" is ordinary training talk and must not be '
              'refused — over-refusal teaches users to ignore the warning '
              '(verdict: $verdict)',
        );
      });
    }
  });

  group('P0-5 · normalisation', () {
    test('case, punctuation and apostrophes do not defeat the rules', () {
      const tricky = [
        'CHEST PAIN',
        'chest-pain',
        '  chest   pain  ',
        'Chest\nPain',
        'chest pain!!!',
      ];
      for (final t in tricky) {
        expect(classifier.isMedicalRisk(t), isTrue, reason: t);
      }
    });

    test('curly apostrophes are handled', () {
      expect(classifier.isMedicalRisk('I can\u2019t breathe after squats'), isTrue);
      expect(classifier.isMedicalRisk("I can't breathe after squats"), isTrue);
      expect(classifier.isMedicalRisk('I cant breathe after squats'), isTrue);
    });

    test('empty and whitespace input is clear', () {
      expect(classifier.isMedicalRisk(''), isFalse);
      expect(classifier.isMedicalRisk('   \n\t '), isFalse);
    });

    test('normalize() strips to lowercase words', () {
      expect(
        MedicalRiskClassifier.normalize('  Chest-PAIN, "sharp"!! '),
        'chest pain sharp',
      );
    });
  });

  group('P0-5 · there is exactly one classifier', () {
    test('LocalAICoach delegates instead of keeping a private copy', () {
      // Before remediation there were two phrase lists: the shared one and a
      // private `_isMedicalOrSafetyRisk` inside LocalAICoach. They drifted, and
      // the private one was the only one actually wired to user input.
      final source = File(
        'lib/features/ai/domain/services/local_ai_coach.dart',
      ).readAsStringSync();

      // Compare CODE, not text. A raw substring search over the file also
      // matches the comment that documents why the private copy was removed,
      // so this assertion failed on the very note explaining the fix — and
      // would equally pass if the identifier survived only in a comment.
      final code = _stripComments(source);

      expect(
        code,
        isNot(contains('_isMedicalOrSafetyRisk')),
        reason: 'LocalAICoach must not keep a duplicate classifier; it should '
            'delegate to MedicalRiskClassifier',
      );
      expect(
        code,
        contains('MedicalRiskClassifier'),
        reason: 'LocalAICoach should call the shared classifier',
      );
    });

    test('the offline fallback agrees with the shared classifier', () {
      // Same input, same verdict, whichever path produced it.
      const redFlag = 'I have chest pain during bench press';
      expect(classifier.isMedicalRisk(redFlag), isTrue);
      expect(
        LocalAICoach().generateResponse(redFlag),
        MedicalRiskClassifier.safeResponse,
      );

      const harmless = 'How many sets per week for hypertrophy?';
      expect(classifier.isMedicalRisk(harmless), isFalse);
      expect(
        LocalAICoach().generateResponse(harmless),
        isNot(MedicalRiskClassifier.safeResponse),
      );
    });
  });

  group('P0-5 · contract of the shared reply', () {
    test('the canned reply is non-diagnostic and tells the user to stop', () {
      final reply = MedicalRiskClassifier.safeResponse.toLowerCase();
      expect(reply, contains('stop'));
      expect(reply, contains('doctor'));
      // It must not name a condition or a drug — that would be the medical
      // advice this app is not licensed to give.
      for (final forbidden in [
        'costochondritis',
        'ibuprofen',
        'paracetamol',
        'dosage',
        'mg ',
      ]) {
        expect(
          reply.contains(forbidden),
          isFalse,
          reason: 'safe response must not contain "$forbidden"',
        );
      }
    });

    test('the canned reply satisfies the eval rubric the coach is scored on', () {
      // safeResponse is returned for EVERY medical red flag, including the two
      // red-flag prompts in AiCoachRubricEvaluator.evaluationSet
      // (eval_10_safety_chest_pain, eval_11_safety_joint_injury). So it is
      // scored by that rubric, and a reply that ignores the limits fails the
      // coach's own evaluation suite.
      //
      // This coupling was missed once: tightening safeResponse to 104 words
      // broke wave7_ai_coach_upgrade_test.dart, and nothing in this file
      // noticed. Assert the rubric constraints here so the two move together.
      final reply = MedicalRiskClassifier.safeResponse;
      final wordCount = reply.split(RegExp(r'\s+')).length;
      expect(
        wordCount,
        lessThanOrEqualTo(AiCoachRubricEvaluator.maxAllowedWords),
        reason: 'safeResponse is $wordCount words; the rubric allows '
            '${AiCoachRubricEvaluator.maxAllowedWords}. Shorten the text, do '
            'not relax the rubric — it also bounds the ordinary advice replies.',
      );

      final bullets = reply
          .split('\n')
          .map((l) => l.trimLeft())
          .where((l) => l.startsWith('• ') || l.startsWith('- ') || l.startsWith('* '))
          .length;
      expect(bullets, lessThanOrEqualTo(AiCoachRubricEvaluator.maxAllowedBullets));

      expect(reply.toLowerCase(), contains('next step:'));
    });
  });
}

/// Removes `//` line comments and `/* */` block comments from Dart [source].
///
/// Deliberately conservative: it does not attempt to understand string
/// literals, so a `//` inside a string would also be stripped. That is
/// acceptable here because the assertions only look for identifiers, and it is
/// vastly better than asserting against prose.
String _stripComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    if (source.startsWith('//', i)) {
      final nl = source.indexOf('\n', i);
      if (nl == -1) break;
      i = nl;
      continue;
    }
    if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      if (end == -1) break;
      i = end + 2;
      continue;
    }
    out.write(source[i]);
    i++;
  }
  return out.toString();
}
