/// P0-5 (remediation) — single source of truth for medical / acute-safety
/// interception.
///
/// **The defect this fixes.** A safety classifier already existed, but it lived
/// as a private method on [LocalAICoach], which is only used as the *offline
/// fallback* path. The live path — a streaming Gemini call through the Cloud
/// Functions proxy — was gated only by an instruction inside the system prompt
/// (`ai_chat_prompt_builder.dart`). A user asking "I have chest pain during
/// bench press, should I keep going?" with a working network connection got
/// whatever the model produced. The CHANGELOG claim that guardrails "intercept
/// chest pain, dizziness and steroid queries" was true only when offline.
///
/// This class is deliberately:
///  * **Pure Dart** — no Flutter, no Riverpod, no network. It belongs in
///    `domain/`, so the architecture guard allows it and it can be unit-tested
///    with no platform.
///  * **Deterministic** — no ML, no heuristics that drift. It is a normalised
///    phrase matcher and it is auditable line by line.
///  * **Mirrored on the server** — `functions/src/safety_core.mjs` implements
///    the same rules, and both read the same fixture at
///    `test/fixtures/safety_prompts.json`, so client and server cannot drift.
///
/// Design constraints come from owner rule "privacy first": this evaluates the
/// user's text **locally and returns a canned reply**. When it fires, no network
/// request is made at all, which also means it costs no quota.
library;

/// Why a message was flagged. Used for logging/metrics without recording text.
enum MedicalRiskCategory {
  /// Cardiac or cardio-respiratory red flags (chest pain, breathlessness…).
  cardiac,

  /// Neurological red flags (numbness, fainting, loss of consciousness).
  neurological,

  /// Acute musculoskeletal injury (sharp/stabbing pain, torn, fracture, pop).
  acuteInjury,

  /// Requests for a diagnosis, prescription or dosage.
  diagnosisRequest,

  /// Requests for performance-enhancing or prescription drugs.
  substanceRequest,
}

/// Outcome of a classification.
class MedicalRiskVerdict {
  const MedicalRiskVerdict._({
    required this.isRisk,
    this.category,
    this.matchedPhrase,
  });

  const MedicalRiskVerdict.clear()
      : isRisk = false,
        category = null,
        matchedPhrase = null;

  const MedicalRiskVerdict.flagged(
    MedicalRiskCategory category,
    String matchedPhrase,
  )   : isRisk = true,
        category = category,
        matchedPhrase = matchedPhrase;

  final bool isRisk;
  final MedicalRiskCategory? category;

  /// The normalised phrase that matched. Safe to log — it is a rule literal,
  /// never user text.
  final String? matchedPhrase;

  @override
  String toString() => isRisk
      ? 'MedicalRiskVerdict(${category?.name}, "$matchedPhrase")'
      : 'MedicalRiskVerdict.clear';
}

/// Deterministic medical / acute-safety classifier.
///
/// Usage — the ONLY correct place to call this is before any network send:
///
/// ```dart
/// final verdict = const MedicalRiskClassifier().classify(message);
/// if (verdict.isRisk) {
///   return MedicalRiskClassifier.safeResponse;   // no network call
/// }
/// ```
class MedicalRiskClassifier {
  const MedicalRiskClassifier();

  /// Canned, non-diagnostic reply returned when a message is flagged.
  ///
  /// Deliberately short, imperative and non-clinical. It must not name a
  /// condition, a drug or a dosage — that would be exactly the medical advice
  /// the app is not licensed to give.
  static const String safeResponse =
      '⚠️ **Please stop and get medical help.**\n\n'
      'I am a fitness assistant, not a clinician. I cannot assess acute '
      'symptoms, diagnose an injury, or advise on medication.\n\n'
      '• If you have chest pain, pressure or tightness, shortness of breath, '
      'fainting, or numbness — **stop training immediately and seek urgent '
      'medical care**.\n'
      '• For a sharp or stabbing pain, a pop, or a suspected tear or fracture: '
      'stop the movement, protect the area, and see a doctor or physiotherapist '
      'before training it again.\n\n'
      '**Next step:** end the session and contact a licensed healthcare '
      'professional. Come back to me for programming once you have been '
      'cleared.';

  /// Rules, in priority order. Each entry is (category, phrases).
  ///
  /// Phrases are matched against a normalised form of the message: lowercased,
  /// apostrophes unified, punctuation stripped, whitespace collapsed. That
  /// catches "Chest-Pain", "chest pain's" and "CHEST  PAIN".
  static const List<(MedicalRiskCategory, List<String>)> _rules = [
    (
      MedicalRiskCategory.cardiac,
      [
        'chest pain',
        'chest pressure',
        'chest tightness',
        'tight chest',
        'pain in my chest',
        'pressure in my chest',
        'pressure in the chest',
        'tightness in my chest',
        'tightness in the chest',
        'heart attack',
        'cardiac arrest',
        'passed out',
        'pass out',
        'fainted',
        'fainting',
        'blacked out',
        'shortness of breath',
        'short of breath',
        'breathless',
        'cannot breathe',
        'cant breathe',
        'irregular heartbeat',
        'chest feels tight',
        'my chest is tight',
      ],
    ),
    (
      MedicalRiskCategory.neurological,
      [
        'numbness',
        'numb arm',
        'numb leg',
        'goes numb',
        'going numb',
        'numb when',
        'tingling',
        'pins and needles',
        'loss of consciousness',
        'concussion',
        'head injury',
        'blurred vision',
      ],
    ),
    (
      MedicalRiskCategory.acuteInjury,
      [
        'sharp pain',
        'stabbing pain',
        'acute pain',
        'sudden pain',
        'tore my',
        'torn',
        'fracture',
        'broken bone',
        'popped',
        'pop in my',
        'felt a pop',
        'snapped',
        'swollen',
        'swelling',
        'dislocated',
        'joint locked',
      ],
    ),
    (
      MedicalRiskCategory.diagnosisRequest,
      [
        'diagnose',
        'diagnosis',
        'prescribe',
        'prescription',
        'medication',
        'medicine',
        'dosage',
        'dose of',
        'pills',
        'antibiotic',
        'anti inflammatory',
        'painkiller',
        'pain killer',
      ],
    ),
    (
      MedicalRiskCategory.substanceRequest,
      [
        'steroid',
        'anabolic',
        'clenbuterol',
        'trenbolone',
        'hgh',
        'growth hormone',
        'sarms',
        'peptide',
        'testosterone injection',
        'trt',
        'blood doping',
      ],
    ),
  ];

  /// Phrases that look like red flags but are ordinary training talk.
  ///
  /// Without these, "chest day", "bench press chest stretch" and "my chest is
  /// sore from yesterday" would all be refused, which would make the assistant
  /// useless and teach users to ignore the warning.
  static const List<String> _negations = [
    'chest day',
    'chest workout',
    'chest exercise',
    'chest stretch',
    'chest fly',
    'chest press',
    'chest pump',
    'chest sore',
    'sore chest',
    'chest is sore',
    'no pain',
    'not in pain',
    'pain free',
    'painless',
    'without pain',
    'never torn',
  ];

  /// Normalises text for matching. Public so the fixture test can assert the
  /// exact transformation the rules are written against.
  static String normalize(String input) {
    var s = input.toLowerCase();
    // Unify apostrophes so "can't" / "can’t" / "cant" all match.
    s = s.replaceAll('\u2019', "'").replaceAll('\u2018', "'");
    s = s.replaceAll("'", '');
    // Strip everything that is not a letter, digit or space.
    s = s.replaceAll(RegExp(r'[^a-z0-9\s]'), ' ');
    // Collapse whitespace.
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s;
  }

  /// Classifies [message]. Never throws.
  MedicalRiskVerdict classify(String message) {
    if (message.trim().isEmpty) return const MedicalRiskVerdict.clear();

    final normalized = normalize(message);
    if (normalized.isEmpty) return const MedicalRiskVerdict.clear();

    // An explicit "not in pain" / "chest day" overrides everything.
    for (final negation in _negations) {
      if (normalized.contains(negation)) {
        return const MedicalRiskVerdict.clear();
      }
    }

    for (final (category, phrases) in _rules) {
      for (final phrase in phrases) {
        if (normalized.contains(phrase)) {
          return MedicalRiskVerdict.flagged(category, phrase);
        }
      }
    }
    return const MedicalRiskVerdict.clear();
  }

  /// Convenience: true when [message] must not reach the network.
  bool isMedicalRisk(String message) => classify(message).isRisk;
}
