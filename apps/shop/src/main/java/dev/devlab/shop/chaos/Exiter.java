package dev.devlab.shop.chaos;

/** Ends the process. A bean, so tests can replace it and survive {@code POST /chaos/crash}. */
@FunctionalInterface
public interface Exiter {

  void exit(int code);
}
