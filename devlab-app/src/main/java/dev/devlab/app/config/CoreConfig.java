package dev.devlab.app.config;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.DevlabCore;
import dev.devlab.core.DevlabHome;
import dev.devlab.core.doctor.DoctorService;
import dev.devlab.core.doctor.SystemInfo;
import dev.devlab.core.engine.LabEngine;
import dev.devlab.core.settings.SettingsStore;
import dev.devlab.core.vm.MultipassProvider;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Path;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration(proxyBeanMethods = false)
public class CoreConfig {

  @Bean
  ContentDirs contentDirs(@Value("${devlab.content-dir:}") String dir) {
    if (!dir.isBlank()) {
      return new ContentDirs(Path.of(dir));
    }
    return ContentDirs.locate(Path.of(""))
        .orElseThrow(() ->
            new IllegalStateException(
                "Lab content not found. Start devlab from its install folder, or set devlab.content-dir to the folder that contains labs/."));
  }

  @Bean
  SettingsStore settingsStore(DevlabHome home) {
    long ram = SystemInfo.host().totalMemoryBytes();
    return new SettingsStore(home.configFile(), () -> DoctorService.recommendedProfile(ram));
  }

  @Bean
  VmProvider vmProvider() {
    return MultipassProvider.createDefault();
  }

  @Bean(destroyMethod = "close")
  DevlabCore devlabCore(
      DevlabHome home, ContentDirs content, VmProvider vms, SettingsStore settings) {
    return DevlabCore.create(home, content, vms, settings::profile);
  }

  @Bean
  LabEngine labEngine(DevlabCore core) {
    return core.engine();
  }
}
