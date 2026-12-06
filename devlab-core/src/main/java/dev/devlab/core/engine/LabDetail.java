package dev.devlab.core.engine;

import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabProgress;

/** Everything the lesson page needs about one lab. {@code readme} is Markdown (not rendered). */
public record LabDetail(Lab lab, String readme, int hintCount, LabProgress progress) {}
