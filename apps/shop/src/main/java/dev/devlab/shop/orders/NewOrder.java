package dev.devlab.shop.orders;

import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;

public record NewOrder(@NotNull Long productId, @Min(1) @Max(1000) int quantity) {}
