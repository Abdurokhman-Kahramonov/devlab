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
}
