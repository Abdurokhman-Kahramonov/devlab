package dev.devlab.core.engine;

import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabProgress;

/**
 * Everything the lesson page needs about one lab. {@code readme} and {@code tutorial} are Markdown
 * (not rendered); {@code tutorial} is null when the lab has no {@code TUTORIAL.md}.
 */
public record LabDetail(
    Lab lab, String readme, String tutorial, int hintCount, LabProgress progress) {}
