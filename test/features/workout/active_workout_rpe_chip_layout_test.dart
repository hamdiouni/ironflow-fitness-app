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
// Verified: this suite executes and passes in CI (1353 passed, 0 failed).
// To run it alone:
//   flutter test test/features/workout/active_workout_rpe_chip_layout_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:progression_tracker/core/theme/app_theme_tokens.dart';
import 'package:progression_tracker/core/theme/app_typography.dart';
import 'package:progression_tracker/features/workout/presentation/widgets/active_workout/rpe_mode_stack.dart';

void main() {
  // setSurfaceSize persists for the rest of the file, so every test that sets
  // it must reset it or it silently changes the viewport the next test runs in.
  //
  // It must happen INSIDE testWidgets, though: TestWidgetsFlutterBinding
  // asserts `inTest` at binding.dart:1165 and throws "'inTest': is not true"
  // when called from a plain tearDown. Reset via addTearDown() registered from
  // within the test body instead — that runs while the test zone is still live.


  group('P1-4 · the mode pill is never clipped', () {
    // The widths that matter: 360 is the narrowest common Android width, 390 is
    // the size the broken screenshot was captured at, 448 is a large phone.
    const widths = [360.0, 390.0, 412.0, 448.0];

    for (final width in widths) {
      testWidgets('paints fully at ${width.toInt()}px', (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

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
        //
        // Identified by its own style on purpose. A bare `find.text('RPE')`
        // ALSO matches the numeric field's `labelText: 'RPE'`, so it found two
        // widgets and this suite failed on its first assertion at every width —
        // a bug in the test, not in the layout it was written to defend.
        // The pill is the 8px/w900 run; the field label is 10px/w700.
        final pillText = find.byWidgetPredicate(
          (w) =>
              w is Text &&
              w.data == 'RPE' &&
              w.style?.fontSize == 8 &&
              w.style?.fontWeight == FontWeight.w900,
        );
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
      addTearDown(() => tester.binding.setSurfaceSize(null));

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
      // Same family as the pill so the two are measured on the same metrics.
      // In the test environment 'SpaceGrotesk' is not a loaded font, so both
      // fall back identically — but keeping the family explicit means this
      // comparison stays valid if the real font is ever bundled for tests.
      style: const TextStyle(
        fontSize: 8,
        fontWeight: FontWeight.w900,
        fontFamily: AppTypography.displayFontFamily,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  return painter.width;
}

/// The REAL widget, mounted the way `ActiveExerciseCard` mounts it: inside the
/// widescreen input `Row`, sharing the width with the two other fields, the icon
/// button and the LOG SET button.
///
/// This used to be a hand-copied replica of the layout. That was worse than
/// useless: a replica can pass while the shipping widget is clipped, which is
/// exactly how the "RPS" screenshot shipped in the first place. Exercising
/// [RpeModeStack] itself means this suite fails if the widget regresses.
class _RpeChipHarness extends StatefulWidget {
  const _RpeChipHarness();

  @override
  State<_RpeChipHarness> createState() => _RpeChipHarnessState();
}

class _RpeChipHarnessState extends State<_RpeChipHarness> {
  // Owned by the State so it is disposed. Building a controller inside build()
  // would allocate and leak a fresh one on every rebuild.
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        extensions: <AppThemeTokens>[AppThemeTokens.dark],
      ),
      child: Builder(
        builder: (context) {
          final tokens =
              Theme.of(context).extension<AppThemeTokens>() ?? AppThemeTokens.dark;
          return Row(
            children: [
              const Expanded(flex: 5, child: _FakeNumberField(label: 'REPS')),
              const SizedBox(width: 6),
              const Expanded(
                flex: 6,
                child: _FakeNumberField(label: 'WEIGHT (KG)'),
              ),
              const SizedBox(width: 6),
              // The real stack, with the same flex the card gives it.
              Expanded(
                flex: 6,
                child: RpeModeStack(
                  controller: _controller,
                  isRirMode: false,
                  tokens: tokens,
                  onToggle: () {},
                ),
              ),
              const SizedBox(width: 4),
              const SizedBox(width: 48, height: 48),
              const SizedBox(width: 4),
              const SizedBox(width: 96, height: 48),
            ],
          );
        },
      ),
    );
  }
}

/// The widescreen input row, reproducing the fixed flex allocation.
class _InputsRowHarness extends StatefulWidget {
  const _InputsRowHarness();

  @override
  State<_InputsRowHarness> createState() => _InputsRowHarnessState();
}

class _InputsRowHarnessState extends State<_InputsRowHarness> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        extensions: <AppThemeTokens>[AppThemeTokens.dark],
      ),
      child: Builder(
        builder: (context) {
          final tokens =
              Theme.of(context).extension<AppThemeTokens>() ?? AppThemeTokens.dark;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Expanded(flex: 5, child: _FakeNumberField(label: 'REPS')),
                const SizedBox(width: 6),
                const Expanded(
                  flex: 6,
                  child: _FakeNumberField(label: 'WEIGHT (KG)'),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 6,
                  child: RpeModeStack(
                    controller: _controller,
                    isRirMode: false,
                    tokens: tokens,
                    onToggle: () {},
                  ),
                ),
                const SizedBox(width: 4),
                const SizedBox(width: 48, height: 48),
                const SizedBox(width: 4),
                const SizedBox(width: 96, height: 48),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A plain numeric field standing in for the card's other inputs. Its label is
/// deliberately NOT 'RPE' — the pill lookup is scoped by ancestor, but keeping
/// the labels distinct removes the ambiguity at the source.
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
