package dev.devlab.app.security;

import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * {@code POST /api/login-code}: a fresh single-use login code, for a second launch or {@code devlab
 * ui} to open the browser at the running instance. Under {@code /api/}, so it needs the master
 * token as {@code Authorization: Bearer} (or the cookie) like every other request.
 */
@RestController
class LoginCodeController {

  private final SessionToken token;

  LoginCodeController(SessionToken token) {
    this.token = token;
  }

  @PostMapping(value = "/api/login-code", produces = MediaType.TEXT_PLAIN_VALUE)
  String issue() {
    return token.issueLoginCode();
  }
}
