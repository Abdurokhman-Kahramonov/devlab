package dev.devlab.core.model;

/** A button shown in the UI while the lab runs, e.g. "Open site" → {@code http://<lb>:80/}. */
public record LabLink(String label, String vm, int port, String path) {}
