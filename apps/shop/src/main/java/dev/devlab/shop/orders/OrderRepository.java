package dev.devlab.shop.orders;

import java.util.List;
import org.springframework.data.jpa.repository.JpaRepository;

public interface OrderRepository extends JpaRepository<ShopOrder, Long> {

  List<ShopOrder> findAllByOrderByIdAsc();
}
