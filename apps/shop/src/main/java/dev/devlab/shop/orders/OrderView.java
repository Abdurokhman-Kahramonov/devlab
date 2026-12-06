package dev.devlab.shop.orders;

import java.time.Instant;

public record OrderView(long id, long productId, int quantity, long totalCents, Instant createdAt) {

  static OrderView of(ShopOrder o) {
    return new OrderView(
        o.getId(), o.getProductId(), o.getQuantity(), o.getTotalCents(), o.getCreatedAt());
  }
}
