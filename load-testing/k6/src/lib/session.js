import http from "k6/http";

const COOKIE_NAME = __ENV.COOKIE_NAME || "access_token";

// El backend marca la cookie como Secure y el jar de K6 no la reenvía por HTTP.
// Se vuelve a registrar en el jar del VU sin el atributo Secure.
export function keepSessionCookie(baseUrl, loginResponse) {
  const found = loginResponse.cookies[COOKIE_NAME];
  if (!found || found.length === 0) {
    return false;
  }
  http.cookieJar().set(baseUrl, COOKIE_NAME, found[0].value, {path: "/"});
  return true;
}
