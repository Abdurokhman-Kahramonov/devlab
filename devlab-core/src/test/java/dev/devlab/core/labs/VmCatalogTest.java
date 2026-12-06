package dev.devlab.core.labs;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.model.VmResources;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class VmCatalogTest {

  @TempDir Path dir;

  @Test
  void standardSizedVm_followsUserProfile() {
    VmCatalog catalog = new VmCatalog(ContentFixture.create(dir).dirs(), new Yaml());

    assertThat(catalog.spec("lab1", "lite").resources()).isEqualTo(new VmResources(1, "1G", "10G"));
    assertThat(catalog.spec("lab1", "standard").resources())
        .isEqualTo(new VmResources(2, "2G", "15G"));
  }

  @Test
  void bigAndExplicitSizes_ignoreUserProfile() {
    ContentFixture f = ContentFixture.create(dir);
    f.write(
        "vms/k8s.yaml",
        "name: k8s\nimage: \"24.04\"\nsize: big\ncloudInit: [base-cloud-init.yaml]\n");
    f.write(
        "vms/ci.yaml",
        "name: ci\nimage: \"24.04\"\nsize: { cpus: 3, memory: 5G, disk: 20G }\ncloudInit: [base-cloud-init.yaml]\n");
    VmCatalog catalog = new VmCatalog(f.dirs(), new Yaml());

    assertThat(catalog.spec("k8s", "lite").resources().cpus()).isEqualTo(4);
    assertThat(catalog.spec("ci", "lite").resources()).isEqualTo(new VmResources(3, "5G", "20G"));
  }

  @Test
  void invalidVmName_isRejected() {
    VmCatalog catalog = new VmCatalog(ContentFixture.create(dir).dirs(), new Yaml());

    assertThat(catalog.exists("../labs/course")).isFalse();
    assertThatThrownBy(() -> catalog.definitionFile("Lab1;rm"))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
