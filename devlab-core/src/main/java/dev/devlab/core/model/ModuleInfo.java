package dev.devlab.core.model;

/** One entry of {@code course.yaml}'s {@code modules:} list. */
public record ModuleInfo(int id, String dir, LocalizedText title) {}
