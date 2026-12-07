package dev.devlab.app.web;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.LabStatus;
import org.junit.jupiter.api.Test;

class LabControllerTest {

  @Test
  void newLabsOpenOnLearn_startedOnesOnPractice() {
    assertThat(LabController.openTab(true, LabStatus.NOT_STARTED)).isEqualTo("learn");
    assertThat(LabController.openTab(true, LabStatus.IN_PROGRESS)).isEqualTo("practice");
    assertThat(LabController.openTab(true, LabStatus.COMPLETED)).isEqualTo("practice");
    assertThat(LabController.openTab(false, LabStatus.NOT_STARTED)).isEqualTo("practice");
  }

  @Test
  void aTabInTheLink_wins_whenTheLabHasIt() {
    assertThat(LabController.openTab(true, LabStatus.IN_PROGRESS, "learn")).isEqualTo("learn");
    assertThat(LabController.openTab(true, LabStatus.NOT_STARTED, "practice"))
        .isEqualTo("practice");
    // No tutorial, no Learn tab; anything else is ignored.
    assertThat(LabController.openTab(false, LabStatus.NOT_STARTED, "learn")).isEqualTo("practice");
    assertThat(LabController.openTab(true, LabStatus.NOT_STARTED, "<x>")).isEqualTo("learn");
    assertThat(LabController.openTab(true, LabStatus.NOT_STARTED, null)).isEqualTo("learn");
  }
}
