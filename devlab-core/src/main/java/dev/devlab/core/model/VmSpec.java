package dev.devlab.core.model;

/** A VM ready to launch: plain name ({@code lab1}, not {@code devlab-lab1}) and resolved size. */
public record VmSpec(String name, String image, VmResources resources) {}
