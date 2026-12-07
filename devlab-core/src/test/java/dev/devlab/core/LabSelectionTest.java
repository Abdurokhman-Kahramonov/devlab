package dev.devlab.core;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import org.junit.jupiter.api.Test;

class LabSelectionTest {

  static final List<String> IDS = List.of("1.1-a", "1.2-b", "2.1-c", "2.3-d", "12.1-e");

  @Test
  void nothingSet_selectsEveryLab() {
    assertThat(LabSelection.select(IDS, null, null)).isEqualTo(IDS);
    assertThat(LabSelection.select(IDS, " ", "")).isEqualTo(IDS);
  }

  @Test
  void module_selectsOnlyThatModulesLabs() {
    assertThat(LabSelection.select(IDS, "", "2")).containsExactly("2.1-c", "2.3-d");
    assertThat(LabSelection.select(IDS, "", "1")).containsExactly("1.1-a", "1.2-b");
  }

  @Test
  void commaList_selectsThoseLabs_inCourseOrder() {
    assertThat(LabSelection.select(IDS, "2.3-d, 1.1-a", null)).containsExactly("1.1-a", "2.3-d");
  }

  @Test
  void bothSet_mustMatchBoth() {
    assertThat(LabSelection.select(IDS, "1.1-a,2.1-c", "2")).containsExactly("2.1-c");
  }

  @Test
  void unknownIdsOrModule_selectNothing() {
    assertThat(LabSelection.select(IDS, "9.9-nope", null)).isEmpty();
    assertThat(LabSelection.select(IDS, null, "7")).isEmpty();
  }
}
