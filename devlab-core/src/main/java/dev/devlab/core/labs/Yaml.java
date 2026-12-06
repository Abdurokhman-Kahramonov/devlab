package dev.devlab.core.labs;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.dataformat.yaml.YAMLMapper;

/**
 * Reads lab content YAML. Lab files come from contributors, so parsing is strict: unknown fields
 * are errors (catches typos like {@code timeoutSecond}) and no polymorphic typing is enabled, so a
 * YAML file can never make the app instantiate arbitrary classes.
 */
public final class Yaml {

  private final YAMLMapper mapper =
      YAMLMapper.builder()
          .enable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
          // Missing numbers become 0 (Jackson 3 fails by default); LabValidator reports them
          // clearly, and unknown-field typos get reported instead of a "null into int" error.
          .disable(DeserializationFeature.FAIL_ON_NULL_FOR_PRIMITIVES)
          .build();

  public <T> T read(Path file, Class<T> type) {
    try (InputStream in = Files.newInputStream(file)) {
      T value = mapper.readValue(in, type);
      if (value == null) {
        throw new LabFormatException(file, "file is empty");
      }
      return value;
    } catch (JacksonException e) {
      throw new LabFormatException(file, describe(e), e);
    } catch (IOException e) {
      throw new LabFormatException(file, "cannot read file: " + e.getMessage(), e);
    }
  }

  /** Parser message plus line number, without Jackson's internal class names. */
  static String describe(JacksonException e) {
    String msg = e.getOriginalMessage();
    int cut = msg.indexOf(" (class ");
    if (cut > 0) {
      msg = msg.substring(0, cut);
    }
    var loc = e.getLocation();
    return loc != null && loc.getLineNr() > 0 ? msg + " (line " + loc.getLineNr() + ")" : msg;
  }

  public YAMLMapper mapper() {
    return mapper;
  }
}
