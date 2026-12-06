package dev.devlab.shop.catalog;

import java.io.Serializable;

/** What the API returns for a product; serializable so it can live in the Redis cache. */
public record ProductView(long id, String name, long priceCents, int stock)
    implements Serializable {

  static ProductView of(Product p) {
    return new ProductView(p.getId(), p.getName(), p.getPriceCents(), p.getStock());
  }
}
