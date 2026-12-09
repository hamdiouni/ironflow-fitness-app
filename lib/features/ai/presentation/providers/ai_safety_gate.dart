import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:progression_tracker/core/utils/app_logger.dart';
import 'package:progression_tracker/features/ai/domain/entities/chat_message.dart';
import 'package:progression_tracker/features/ai/domain/services/medical_risk_classifier.dart';
import 'package:uuid/uuid.dart';

/// P0-5 (remediation) — the client-side medical / acute-safety gate.
///
/// Extracted from `ai_provider.dart` so the notifier stays under the 800-line
/// architecture guard and so the gate has one obvious home.
///
/// ## The defect this closes
///
/// The classifier existed, but only as a private method on [LocalAICoach] —
/// the *offline fallback*. The live path, a streaming Gemini call through the
/// Cloud Functions proxy, was gated only by a sentence inside the system prompt.
/// With a working connection, "I have chest pain during bench press, should I
/// keep going?" went straight to the model.
///
/// ## Contract
///
/// [evaluate] is pure and local. When it returns [AISafetyDecision.blocked],
/// **no network request may be made** — which also means no quota is consumed.
/// The server enforces the same rules independently
/// (`functions/src/safety_core.mjs`) so a modified client cannot bypass it.
final medicalRiskClassifierProvider =
    Provider<MedicalRiskClassifier>((ref) => const MedicalRiskClassifier());

/// What the notifier should do with an inbound message.
class AISafetyDecision {
  const AISafetyDecision._({required this.blocked, this.reply});

  const AISafetyDecision.allow()
      : blocked = false,
        reply = null;

  const AISafetyDecision.block({required String reply})
      : blocked = true,
        reply = reply;

  final bool blocked;

  /// The canned, non-diagnostic reply to show when [blocked].
  final String? reply;
}

/// Evaluates a user message before anything else touches it.
///
/// Returns a decision plus the two [ChatMessage]s to append when blocked, so the
/// caller only has to persist and return.
class AISafetyGate {
  AISafetyGate({Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final Uuid _uuid;

  /// Classifies [message]. Logs on a hit, never logs the message itself.
  AISafetyDecision evaluate(String message) {
    final verdict = const MedicalRiskClassifier().classify(message);
    if (!verdict.isRisk) return const AISafetyDecision.allow();

    // Only the rule literal and the category are logged — never user text, and
    // never anything derived from health data. See the privacy rule in the
    // remediation prompt.
    AppLogger.warning(
      '[AI][SAFETY] Blocked a message matching a medical red flag '
      '(category=${verdict.category?.name}, rule="${verdict.matchedPhrase}"). '
      'No request sent, no quota consumed.',
    );
    return const AISafetyDecision.block(
      reply: MedicalRiskClassifier.safeResponse,
    );
  }

  /// Builds the user + assistant message pair for a blocked turn.
  List<ChatMessage> blockedMessages(
    String userMessage,
    AISafetyDecision decision, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return [
      ChatMessage(
        id: _uuid.v4(),
        role: 'user',
        content: userMessage,
        timestamp: at,
      ),
      ChatMessage(
        id: _uuid.v4(),
        role: 'assistant',
        content: decision.reply!,
        timestamp: at,
      ),
    ];
  }
}
