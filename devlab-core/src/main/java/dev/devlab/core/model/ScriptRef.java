package dev.devlab.core.model;

/** {@code setup:} / {@code check:} in lab.yaml: which VM runs which script, with a timeout. */
public record ScriptRef(String on, String script, int timeoutSeconds) {}
