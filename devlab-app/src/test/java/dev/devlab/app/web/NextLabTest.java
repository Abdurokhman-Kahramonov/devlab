package dev.devlab.app.web;

import static dev.devlab.app.web.MissingRequiresTest.lab;
import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.LabStatus;
import dev.devlab.core.model.LocalizedText;
import dev.devlab.core.model.ModuleInfo;
import java.util.List;
import org.junit.jupiter.api.Test;

class NextLabTest {

  static Course course(LabSummary... labs) {
    return new Course(
        List.of(
            new CourseModule(
                new ModuleInfo(1, "01-foundation", LocalizedText.en("Foundation")),
                List.of(labs))));
  }

  @Test
  void freshCourse_startsAtTheFirstLab() {
    var next =
        PageController.nextLab(
            course(lab("1.1-a", LabStatus.NOT_STARTED), lab("1.2-b", LabStatus.NOT_STARTED)));

    assertThat(next).hasValueSatisfying(n -> assertThat(n.lab().id()).isEqualTo("1.1-a"));
    assertThat(next.get().kind()).isEqualTo(PageController.Kind.START);
  }

  @Test
  void labInProgress_winsOverAnEarlierNotStartedOne() {
    var next =
        PageController.nextLab(
            course(
                lab("1.1-a", LabStatus.NOT_STARTED),
                lab("1.2-b", LabStatus.COMPLETED),
                lab("1.3-c", LabStatus.IN_PROGRESS)));

    assertThat(next.get().lab().id()).isEqualTo("1.3-c");
    assertThat(next.get().kind()).isEqualTo(PageController.Kind.CONTINUE);
  }

  @Test
  void severalInProgress_theMostRecentlyStartedWins() {
    var earlier = java.time.Instant.parse("2026-12-01T10:00:00Z");
    var later = java.time.Instant.parse("2026-12-05T10:00:00Z");
    var next =
        PageController.nextLab(
            course(
                lab("1.1-a", LabStatus.IN_PROGRESS, earlier),
                lab("1.2-b", LabStatus.IN_PROGRESS, later),
                lab("1.3-c", LabStatus.IN_PROGRESS, null)));

    assertThat(next.get().lab().id()).isEqualTo("1.2-b");
    assertThat(next.get().kind()).isEqualTo(PageController.Kind.CONTINUE);
  }

  @Test
  void equalOrUnknownStartTimes_courseOrderWins() {
    var same = java.time.Instant.parse("2026-12-01T10:00:00Z");
    var tie =
        PageController.nextLab(
            course(
                lab("1.1-a", LabStatus.IN_PROGRESS, same),
                lab("1.2-b", LabStatus.IN_PROGRESS, same),
                lab("1.3-c", LabStatus.IN_PROGRESS, null)));
    var unknown =
        PageController.nextLab(
            course(
                lab("1.1-a", LabStatus.IN_PROGRESS, null),
                lab("1.2-b", LabStatus.IN_PROGRESS, null)));

    assertThat(tie.get().lab().id()).isEqualTo("1.1-a");
    assertThat(unknown.get().lab().id()).isEqualTo("1.1-a");
  }

  @Test
  void afterSomeAreDone_pointsToTheNextNotStarted() {
    var next =
        PageController.nextLab(
            course(lab("1.1-a", LabStatus.COMPLETED), lab("1.2-b", LabStatus.NOT_STARTED)));

    assertThat(next.get().lab().id()).isEqualTo("1.2-b");
    assertThat(next.get().kind()).isEqualTo(PageController.Kind.NEXT);
  }

  @Test
  void allDone_orEmpty_hasNoNextLab() {
    assertThat(PageController.nextLab(course(lab("1.1-a", LabStatus.COMPLETED)))).isEmpty();
    assertThat(PageController.nextLab(new Course(List.of()))).isEmpty();
  }
}
