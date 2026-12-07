package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.Difficulty;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.LocalizedText;
import dev.devlab.core.model.ModuleInfo;
import java.util.List;
import org.junit.jupiter.api.Test;

class MissingRequiresTest {

  static LabSummary lab(String id, LabStatus status) {
    return lab(id, status, null);
  }

  static LabSummary lab(String id, LabStatus status, java.time.Instant startedAt) {
    return new LabSummary(
        id, LocalizedText.en(id), Difficulty.EASY, 10, List.of(), status, startedAt);
  }

  final Course course =
      new Course(
          List.of(
              new CourseModule(
                  new ModuleInfo(1, "01-foundation", LocalizedText.en("Foundation")),
                  List.of(
                      lab("1.1-a", LabStatus.COMPLETED),
                      lab("1.2-b", LabStatus.IN_PROGRESS),
                      lab("1.3-c", LabStatus.NOT_STARTED)))));

  @Test
  void completedLabs_areNotRecommendedAgain() {
    assertThat(LabController.missingRequires(List.of("1.1-a", "1.2-b", "1.3-c"), course))
        .extracting(LabSummary::id)
        .containsExactly("1.2-b", "1.3-c");
  }

  @Test
  void allDone_orNoneRequired_isEmpty() {
    assertThat(LabController.missingRequires(List.of("1.1-a"), course)).isEmpty();
    assertThat(LabController.missingRequires(List.of(), course)).isEmpty();
  }
}
