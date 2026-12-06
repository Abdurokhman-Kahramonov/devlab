package dev.devlab.core.vm;

/** What {@code doctor} shows about the VM manager. Fields are empty strings when unknown. */
public record ProviderInfo(
    String name, String version, String daemonVersion, String driver, String binary) {}
