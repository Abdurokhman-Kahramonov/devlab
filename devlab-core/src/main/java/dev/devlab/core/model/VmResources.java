package dev.devlab.core.model;

/** CPU, memory and disk of a VM, in Multipass notation ({@code 2G}, {@code 15G}). */
public record VmResources(int cpus, String memory, String disk) {}
