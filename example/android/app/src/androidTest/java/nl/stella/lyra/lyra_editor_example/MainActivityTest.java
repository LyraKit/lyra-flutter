package nl.stella.lyra.lyra_editor_example;

import androidx.test.rule.ActivityTestRule;
import dev.flutter.plugins.integration_test.FlutterTestRunner;
import org.junit.Rule;
import org.junit.runner.RunWith;

/** Runs the Dart integration tests (integration_test/) as an Android instrumentation test. */
@RunWith(FlutterTestRunner.class)
public class MainActivityTest {
  /** The app's activity, started by the runner for each Dart test. */
  @Rule
  public ActivityTestRule<MainActivity> rule = new ActivityTestRule<>(MainActivity.class, true, false);
}
