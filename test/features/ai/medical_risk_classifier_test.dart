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
// UNVERIFIED: STATIC MODE — never executed. Run with:
//   flutter test test/features/ai/medical_risk_classifier_test.dart
//   cd functions && npm test

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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

      expect(
        source,
        isNot(contains('_isMedicalOrSafetyRisk')),
        reason: 'LocalAICoach must not keep a duplicate classifier; it should '
            'delegate to MedicalRiskClassifier',
      );
      expect(
        source,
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
  });
}
