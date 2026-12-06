package dev.devlab.shop.web;

import org.springframework.http.HttpStatus;

/** An error the API client caused; becomes a problem-details response with {@link #status()}. */
public class ShopException extends RuntimeException {

  private final HttpStatus status;

  private ShopException(HttpStatus status, String message) {
    super(message);
    this.status = status;
  }

  public static ShopException notFound(String message) {
    return new ShopException(HttpStatus.NOT_FOUND, message);
  }

  public static ShopException badRequest(String message) {
    return new ShopException(HttpStatus.BAD_REQUEST, message);
  }

  public HttpStatus status() {
    return status;
  }
}
