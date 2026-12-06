package dev.devlab.shop.web;

import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

/** Turns {@link ShopException} into RFC 9457 problem details (never a stack trace). */
@RestControllerAdvice
class ApiErrors {

  @ExceptionHandler(ShopException.class)
  ProblemDetail shop(ShopException e) {
    return ProblemDetail.forStatusAndDetail(e.status(), e.getMessage());
  }
}
