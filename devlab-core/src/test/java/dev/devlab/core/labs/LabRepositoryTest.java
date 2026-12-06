package dev.devlab.core.labs;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.Difficulty;
import dev.devlab.core.model.Lab;
import java.nio.file.Path;
import java.util.Locale;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class LabRepositoryTest {

  @TempDir Path dir;

  @Test
  void loadsCourseAndLab() {
    LabRepository repo = new LabRepository(ContentFixture.create(dir).dirs(), new Yaml());

    assertThat(repo.problems()).isEmpty();
    assertThat(repo.course().modules()).hasSize(1);
    Lab lab = repo.find("1.1-hello").orElseThrow();
    assertThat(lab.definition().title().get(Locale.forLanguageTag("uz"))).isEqualTo("Salom");
    assertThat(lab.definition().title().get(Locale.GERMAN)).isEqualTo("Say hello");
    assertThat(lab.definition().difficulty()).isEqualTo(Difficulty.EASY);
    // "on" is a YAML 1.1 boolean keyword; it must still work as a field name
    assertThat(lab.definition().setup().getFirst().on()).isEqualTo("lab1");
    assertThat(lab.definition().links().getFirst().port()).isEqualTo(80);
  }

  @Test
  void resolvesShortNumber() {
    LabRepository repo = new LabRepository(ContentFixture.create(dir).dirs(), new Yaml());

    assertThat(repo.resolve("1.1")).map(Lab::id).contains("1.1-hello");
    assertThat(repo.resolve("1.2")).isEmpty();
    assertThat(repo.resolve("../../etc")).isEmpty();
  }

  @Test
  void find_rejectsInvalidIds() {
    LabRepository repo = new LabRepository(ContentFixture.create(dir).dirs(), new Yaml());

    assertThat(repo.find("../1.1-hello")).isEmpty();
    assertThat(repo.find(null)).isEmpty();
  }

  @Test
  void brokenLab_isReported_notThrown() {
    ContentFixture f = ContentFixture.create(dir).labYaml("id: [unclosed\n");

    LabRepository repo = new LabRepository(f.dirs(), new Yaml());

    assertThat(repo.labs()).isEmpty();
    assertThat(repo.problems())
        .singleElement()
        .satisfies(p -> assertThat(p.file()).endsWith(Path.of("lab.yaml")));
  }

  @Test
  void unknownFormatVersion_isRefused() {
    ContentFixture f =
        ContentFixture.create(dir).write("labs/course.yaml", "formatVersion: 2\nmodules: []\n");

    LabRepository repo = new LabRepository(f.dirs(), new Yaml());

    assertThat(repo.problems())
        .singleElement()
        .satisfies(p -> assertThat(p.message()).contains("formatVersion 2"));
  }

  @Test
  void crlfYaml_isParsed() {
    ContentFixture f =
        ContentFixture.create(dir).labYaml(ContentFixture.LAB_YAML.replace("\n", "\r\n"));

    assertThat(new LabRepository(f.dirs(), new Yaml()).find("1.1-hello")).isPresent();
  }
}
