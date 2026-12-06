package dev.devlab.shop.orders;

import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import java.time.Instant;

/** An order for one product. Named ShopOrder because ORDER is an SQL keyword. */
@Entity
@Table(name = "orders")
public class ShopOrder {

  @Id
  @GeneratedValue(strategy = GenerationType.IDENTITY)
  private Long id;

  private long productId;
  private int quantity;
  private long totalCents;
  private Instant createdAt;

  protected ShopOrder() {}

  ShopOrder(long productId, int quantity, long totalCents, Instant createdAt) {
    this.productId = productId;
    this.quantity = quantity;
    this.totalCents = totalCents;
    this.createdAt = createdAt;
  }

  public Long getId() {
    return id;
  }

  public long getProductId() {
    return productId;
  }

  public int getQuantity() {
    return quantity;
  }

  public long getTotalCents() {
    return totalCents;
  }

  public Instant getCreatedAt() {
    return createdAt;
  }
}
