// Driver host for `flutter drive` performance traces.
//
// P1-9 / P2-3 (remediation): real frame timings can only be captured from a
// profile-mode run on a device. `flutter test` on a debug VM cannot measure
// frames — see test/performance/screen_render_smoke_test.dart for the honest
// rename of the old "frame budget" file.
//
// integration_test/wave2_screen_performance_trace_test.dart already calls
// `binding.traceAction(...)`, which makes
// IntegrationTestWidgetsFlutterBinding emit a timeline summary. The default
// driver below writes that summary to disk and relays the result to the host.

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver();
