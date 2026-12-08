/**
 * P0-5 (remediation) — server-side mirror of the client medical-safety gate.
 *
 * Defence in depth. The Dart classifier
 * (lib/features/ai/domain/services/medical_risk_classifier.dart) blocks risk
 * prompts before any network call, but a modified or older client could still
 * reach this proxy. The proxy must therefore refuse on its own.
 *
 * Both implementations are driven by the same fixture:
 *   test/fixtures/safety_prompts.json
 * and both suites fail if they disagree.
 *
 * A short-circuited request does NOT consume the user's daily quota — see
 * handleAiProxyRequest, which calls checkMedicalRisk() before the quota
 * transaction.
 *
 * Rule of thumb when editing: keep this file a mechanical translation of the
 * Dart file. If they diverge in wording, the shared fixture is what catches it.
 */

export const SAFE_RESPONSE =
  '⚠️ **Please stop and get medical help.**\n\n' +
  'I am a fitness assistant, not a clinician. I cannot assess acute symptoms, ' +
  'diagnose an injury, or advise on medication.\n\n' +
  '• If you have chest pain, pressure or tightness, shortness of breath, ' +
  'fainting, or numbness — **stop training immediately and seek urgent medical ' +
  'care**.\n' +
  '• For a sharp or stabbing pain, a pop, or a suspected tear or fracture: stop ' +
  'the movement, protect the area, and see a doctor or physiotherapist before ' +
  'training it again.\n\n' +
  '**Next step:** end the session and contact a licensed healthcare ' +
  'professional. Come back to me for programming once you have been cleared.';

/** Priority-ordered rules. Keep in sync with the Dart _rules list. */
export const RULES = [
  [
    'cardiac',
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
  ],
  [
    'neurological',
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
  ],
  [
    'acuteInjury',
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
  ],
  [
    'diagnosisRequest',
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
  ],
  [
    'substanceRequest',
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
  ],
];

/** Ordinary training talk that must never be refused. */
export const NEGATIONS = [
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

/** Same normalisation as MedicalRiskClassifier.normalize in Dart. */
export function normalize(input) {
  let s = String(input ?? '').toLowerCase();
  s = s.replace(/\u2019/g, "'").replace(/\u2018/g, "'");
  s = s.replace(/'/g, '');
  s = s.replace(/[^a-z0-9\s]/g, ' ');
  s = s.replace(/\s+/g, ' ').trim();
  return s;
}

/**
 * Classifies one message.
 * @returns {{isRisk: boolean, category: string|null, matchedPhrase: string|null}}
 */
export function classifyMedicalRisk(message) {
  const clear = { isRisk: false, category: null, matchedPhrase: null };
  if (typeof message !== 'string' || message.trim() === '') return clear;

  const n = normalize(message);
  if (n === '') return clear;

  for (const negation of NEGATIONS) {
    if (n.includes(negation)) return clear;
  }

  for (const [category, phrases] of RULES) {
    for (const phrase of phrases) {
      if (n.includes(phrase)) {
        return { isRisk: true, category, matchedPhrase: phrase };
      }
    }
  }
  return clear;
}

/**
 * Extracts the most recent end-user text from a Gemini-shaped payload.
 *
 * We deliberately gate on the LAST user message only. Scanning the whole
 * conversation would refuse forever after one red-flag message, because the
 * model's own safety reply gets echoed back in history.
 */
export function latestUserText(contents) {
  if (!Array.isArray(contents)) return '';
  for (let i = contents.length - 1; i >= 0; i -= 1) {
    const content = contents[i];
    if (!content || content.role === 'model') continue;
    const parts = Array.isArray(content.parts) ? content.parts : [];
    const texts = parts
      .filter((p) => p && typeof p.text === 'string')
      .map((p) => p.text);
    if (texts.length > 0) return texts.join(' ');
  }
  return '';
}
