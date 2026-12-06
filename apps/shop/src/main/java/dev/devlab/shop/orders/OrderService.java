package dev.devlab.shop.orders;

import dev.devlab.shop.catalog.Product;
import dev.devlab.shop.catalog.ProductRepository;
import dev.devlab.shop.catalog.ProductService;
import dev.devlab.shop.web.ShopException;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.cache.annotation.CacheEvict;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class OrderService {

  private static final Logger log = LoggerFactory.getLogger(OrderService.class);

  private final OrderRepository orders;
  private final ProductRepository products;
  private final Clock clock = Clock.systemUTC();

  OrderService(OrderRepository orders, ProductRepository products) {
    this.orders = orders;
    this.products = products;
  }

  @Transactional(readOnly = true)
  public List<OrderView> list() {
    return orders.findAllByOrderByIdAsc().stream().map(OrderView::of).toList();
  }

  @Transactional(readOnly = true)
  public OrderView get(long id) {
    return orders
        .findById(id)
        .map(OrderView::of)
        .orElseThrow(() -> ShopException.notFound("No order with id " + id));
  }

  /** Places an order and takes the items out of stock; the cached product is dropped. */
  @Transactional
  @CacheEvict(cacheNames = ProductService.CACHE, key = "#order.productId()")
  public OrderView place(NewOrder order) {
    Product product =
        products
            .findForUpdate(order.productId())
            .orElseThrow(() -> ShopException.badRequest("No product with id " + order.productId()));
    if (order.quantity() > product.getStock()) {
      throw ShopException.badRequest(
          "Not enough stock for '"
              + product.getName()
              + "': "
              + product.getStock()
              + " left, "
              + order.quantity()
              + " ordered");
    }
    product.take(order.quantity());
    ShopOrder saved =
        orders.save(
            new ShopOrder(
                product.getId(),
                order.quantity(),
                product.getPriceCents() * order.quantity(),
                Instant.now(clock)));
    log.info(
        "order {} placed: product={} quantity={} total_cents={}",
        saved.getId(),
        saved.getProductId(),
        saved.getQuantity(),
        saved.getTotalCents());
    return OrderView.of(saved);
  }
}
