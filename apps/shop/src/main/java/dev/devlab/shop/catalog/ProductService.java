package dev.devlab.shop.catalog;

import dev.devlab.shop.web.ShopException;
import java.util.List;
import org.springframework.cache.annotation.Cacheable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class ProductService {

  public static final String CACHE = "products";

  private final ProductRepository products;

  ProductService(ProductRepository products) {
    this.products = products;
  }

  @Transactional(readOnly = true)
  public List<ProductView> list() {
    return products.findAllByOrderByIdAsc().stream().map(ProductView::of).toList();
  }

  /** Cached: Redis when REDIS_HOST is set, in-process otherwise (see CacheConfig). */
  @Cacheable(CACHE)
  @Transactional(readOnly = true)
  public ProductView get(long id) {
    return products
        .findById(id)
        .map(ProductView::of)
        .orElseThrow(() -> ShopException.notFound("No product with id " + id));
  }

  @Transactional
  public ProductView create(NewProduct p) {
    return ProductView.of(products.save(new Product(p.name().strip(), p.priceCents(), p.stock())));
  }
}
