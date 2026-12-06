package dev.devlab.core.model;

import java.util.Optional;

/** A devlab VM as seen by the provider. {@code name} is the plain name ({@code lab1}). */
public record VmStatus(String name, VmState state, String ipv4) {

  public Optional<String> ipv4Address() {
    return Optional.ofNullable(ipv4);
  }
}
