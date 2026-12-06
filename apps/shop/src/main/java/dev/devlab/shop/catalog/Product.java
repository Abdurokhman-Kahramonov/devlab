package dev.devlab.shop.catalog;

import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity
@Table(name = "products")
public class Product {

  @Id
  @GeneratedValue(strategy = GenerationType.IDENTITY)
  private Long id;

  private String name;
  private long priceCents;
  private int stock;

  protected Product() {}

  public Product(String name, long priceCents, int stock) {
    this.name = name;
    this.priceCents = priceCents;
    this.stock = stock;
  }

  public Long getId() {
    return id;
  }

  public String getName() {
    return name;
  }

  public long getPriceCents() {
    return priceCents;
  }

  public int getStock() {
    return stock;
  }

  /** Takes {@code quantity} items out of stock; the caller has checked there are enough. */
  public void take(int quantity) {
    if (quantity > stock) {
      throw new IllegalStateException("not enough stock");
    }
    stock -= quantity;
  }
}
