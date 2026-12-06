package dev.devlab.core.labs;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.file.Path;
import java.util.List;
import java.util.function.Consumer;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;

class LabValidatorTest {

  @TempDir Path dir;

  private List<String> lint(ContentFixture f) {
    return new LabValidator(new Yaml())
        .validate(f.dirs()).stream().map(LintProblem::message).toList();
  }

  @Test
  void validContent_hasNoProblems() {
    assertThat(lint(ContentFixture.create(dir))).isEmpty();
  }

  static Stream<Arguments> brokenContent() {
    String y = ContentFixture.LAB_YAML;
    return Stream.of(
        broken(
            "unknown field (typo)",
            f -> f.labYaml(y.replace("timeoutSeconds: 30", "timeoutSecond: 30")),
            "timeoutSecond"),
        broken(
            "id does not match folder",
            f -> f.labYaml(y.replace("id: 1.1-hello", "id: 1.1-other")),
            "must match folder name"),
        broken(
            "bad id pattern",
            f -> f.labYaml(y.replace("id: 1.1-hello", "id: Hello")),
            "id must match"),
        broken(
            "missing title.en",
            f -> f.labYaml(y.replace("  en: Say hello\n", "")),
            "title.en is required"),
        broken(
            "unknown VM",
            f -> f.labYaml(y.replace("vms: [lab1]", "vms: [lab1, web9]")),
            "'web9' has no definition"),
        broken(
            "setup.on not in vms",
            f ->
                f.labYaml(
                    y.replace("  on: lab1\n  script: setup.sh", "  on: web1\n  script: setup.sh")),
            "setup.on must be one of vms"),
        broken(
            "missing check script",
            f -> f.delete("labs/01-foundation/1.1-hello/check.sh"),
            "check.script not found"),
        broken(
            "hint path traversal",
            f -> f.labYaml(y.replace("hints: [hints/1.md]", "hints: [../../../vms/lab1.yaml]")),
            "must stay inside"),
        broken(
            "missing solution",
            f -> f.delete("labs/01-foundation/1.1-hello/solution/solve.sh"),
            "solution not found"),
        broken(
            "missing README",
            f -> f.delete("labs/01-foundation/1.1-hello/README.md"),
            "README not found"),
        broken(
            "CRLF script",
            f ->
                f.write(
                    "labs/01-foundation/1.1-hello/setup.sh", "#!/usr/bin/env bash\r\necho hi\r\n"),
            "CRLF"),
        broken(
            "wrong shebang",
            f -> f.write("labs/01-foundation/1.1-hello/check.sh", "#!/bin/sh\necho hi\n"),
            "must start with"),
        broken(
            "zero timeout",
            f -> f.labYaml(y.replace("timeoutSeconds: 60", "timeoutSeconds: 0")),
            "setup.timeoutSeconds must be > 0"),
        broken(
            "unknown profile",
            f -> f.labYaml(y.replace("profile: lite", "profile: huge")),
            "unknown profile"),
        broken(
            "requires unknown lab",
            f -> f.labYaml(y.replace("requires: []", "requires: [9.9-nope]")),
            "requires unknown lab"),
        broken("bad link port", f -> f.labYaml(y.replace("port: 80", "port: 70000")), "link port"),
        broken(
            "bad difficulty",
            f -> f.labYaml(y.replace("difficulty: easy", "difficulty: trivial")),
            "trivial"),
        broken(
            "id does not match module/order",
            f -> f.labYaml(y.replace("order: 1", "order: 2")),
            "<module>.<order>-"),
        broken(
            "VM name differs from file",
            f ->
                f.write(
                    "vms/lab1.yaml",
                    "name: lab2\nimage: \"24.04\"\nsize: standard\ncloudInit: [base-cloud-init.yaml]\n"),
            "must match the file name"),
        broken(
            "missing cloud-init file",
            f ->
                f.write(
                    "vms/lab1.yaml",
                    "name: lab1\nimage: \"24.04\"\nsize: standard\ncloudInit: [nope.yaml]\n"),
            "cloudInit file not found"),
        broken(
            "lite profile missing",
            f ->
                f.write(
                    "vms/profiles.yaml",
                    "standard: { cpus: 2, memory: 2G, disk: 15G }\nbig: { cpus: 4, memory: 6G, disk: 30G }\n"),
            "profile 'lite' is required"),
        broken(
            "module folder missing",
            f ->
                f.write(
                    "labs/course.yaml",
                    "formatVersion: 1\nmodules:\n  - id: 1\n    dir: 01-foundation\n    title: { en: F }\n  - id: 2\n    dir: 02-missing\n    title: { en: G }\n"),
            "module folder not found"));
  }

  private static Arguments broken(String name, Consumer<ContentFixture> breaker, String expected) {
    return Arguments.of(name, breaker, expected);
  }

  @ParameterizedTest(name = "{0}")
  @MethodSource("brokenContent")
  void brokenContent_isReported(String name, Consumer<ContentFixture> breaker, String expected) {
    ContentFixture f = ContentFixture.create(dir);
    breaker.accept(f);

    assertThat(lint(f)).anySatisfy(m -> assertThat(m).contains(expected));
  }
}
