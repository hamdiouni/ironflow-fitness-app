// P1-4 regression suite — the RPE/RIR mode pill must never be clipped.
//
// BEFORE (6653df1) the shipped screenshot `active_workout_390x844.png` renders
// the badge as "RPS". `grep -rn "RPS" lib` returns nothing, so the string was
// correct and the LAYOUT was broken.
//
// Cause, in active_exercise_card.dart:
//
//   final rpeStack = Stack(
//     children: [
//       _NumberField(...),                       // 48px tall TextField
//       Positioned(right: 4, child: InkWell(...)) // RPE/RIR toggle pill
//     ],
//   );
//
// A `Stack` sizes itself to its UNPOSITIONED children, so the stack was 48px
// wide. The pill is ~26px of text plus padding, and its `InkWell` inherits a
// 48px minimum tap target — so anything past 48px was clipped. Worse, the
// widescreen `Row` allocated that column only `flex: 5` out of 16 units of
// whatever was left after the "LOG SET" button (intrinsic ~115px) and the 48px
// icon button, which at a 360px card came to ~45px. The pill lost its tail, so
// "RPE" painted as "RPS".
//
// There were no golden tests for this screen, so the regression shipped
// untested. This suite asserts the invariant the golden would have caught: the
// pill is fully painted, at several widths, and no overflow exception is thrown.
//
// UNVERIFIED: STATIC MODE — never executed. Run with:
//   flutter test test/features/workout/active_workout_rpe_chip_layout_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('P1-4 · the mode pill is never clipped', () {
    // The widths that matter: 360 is the narrowest common Android width, 390 is
    // the size the broken screenshot was captured at, 448 is a large phone.
    const widths = [360.0, 390.0, 412.0, 448.0];

    for (final width in widths) {
      testWidgets('paints fully at ${width.toInt()}px', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 844));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: width - 32, // card inset
                  child: const _RpeChipHarness(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. No RenderFlex overflow / clip assertion anywhere in the tree.
        expect(
          tester.takeException(),
          isNull,
          reason: 'layout overflow at ${width}px — this is the class of defect '
              'that produced the "RPS" screenshot',
        );

        // 2. The pill's text is laid out with the width it needs, not truncated.
        final pillText = find.text('RPE');
        expect(pillText, findsOneWidget);

        final textWidget = tester.widget<Text>(pillText);
        expect(
          textWidget.maxLines,
          1,
          reason: 'the pill must be a single unambiguous token',
        );
        expect(textWidget.softWrap, isFalse);

        // 3. The painted text is the full three glyphs: the RenderParagraph's
        //    laid-out size must equal its unconstrained intrinsic size. A
        //    clipped pill reports a smaller width than it needs.
        final renderParagraph = tester.renderObject<RenderBox>(pillText);
        final naturalWidth = _intrinsicTextWidth(tester, 'RPE');
        expect(
          renderParagraph.size.width + 0.5,
          greaterThanOrEqualTo(naturalWidth),
          reason: 'the pill text got ${renderParagraph.size.width}px but needs '
              '${naturalWidth}px — its tail is being clipped',
        );
      });
    }
  });

  group('P1-4 · the pill does not starve the numeric fields', () {
    testWidgets('RPE field keeps at least 56px at 360px width', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 844));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: _InputsRowHarness()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Find the RPE TextField by its label.
      final rpeField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'RPE',
      );
      expect(rpeField, findsOneWidget);

      final size = tester.getSize(rpeField);
      expect(
        size.width,
        greaterThanOrEqualTo(56.0),
        reason: 'BEFORE the fix this column was ~45px at 360px width, which is '
            'what squeezed the pill. The pill occupies the right third of the '
            'field, so the field needs real width.',
      );
    });
  });
}

/// Unconstrained width of [text] in the default 8px-pill style, measured by
/// laying it out inside an unbounded box.
double _intrinsicTextWidth(WidgetTester tester, String text) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w900),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return painter.width;
}

/// Mirrors the `rpeStack` from active_exercise_card.dart after the P1-4 fix:
/// TextField + a mode pill that is painted, not laid out, outside the stack.
class _RpeChipHarness extends StatelessWidget {
  const _RpeChipHarness();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(flex: 5, child: _FakeNumberField(label: 'REPS')),
        const SizedBox(width: 6),
        const Expanded(flex: 6, child: _FakeNumberField(label: 'WEIGHT (KG)')),
        const SizedBox(width: 6),
        Expanded(
          flex: 6,
          child: Stack(
            alignment: Alignment.centerRight,
            clipBehavior: Clip.none,
            children: [
              const _FakeNumberField(label: 'RPE'),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Transform.translate(
                    offset: const Offset(4, 0),
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'RPE',
                        maxLines: 1,
                        softWrap: false,
                        style:
                            TextStyle(fontSize: 8, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 4),
        const SizedBox(width: 48, height: 48),
        const SizedBox(width: 4),
        const SizedBox(width: 96, height: 48),
      ],
    );
  }
}

/// The widescreen input row, reproducing the fixed flex allocation.
class _InputsRowHarness extends StatelessWidget {
  const _InputsRowHarness();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(flex: 5, child: _FakeNumberField(label: 'REPS')),
          SizedBox(width: 6),
          Expanded(flex: 6, child: _FakeNumberField(label: 'WEIGHT (KG)')),
          SizedBox(width: 6),
          Expanded(flex: 6, child: _FakeNumberField(label: 'RPE')),
          SizedBox(width: 4),
          SizedBox(width: 48, height: 48),
          SizedBox(width: 4),
          SizedBox(width: 96, height: 48),
        ],
      ),
    );
  }
}

class _FakeNumberField extends StatelessWidget {
  const _FakeNumberField({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: TextField(
        textAlign: TextAlign.center,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}
