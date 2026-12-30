let
  # Neither nixpkgs' lib nor builtins can encode a string, and doing it in a derivation
  # would make every devShell import from it.
  toBase64 =
    lib: input:
    let
      alphabet = lib.stringToCharacters "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
      bytes = map lib.strings.charToInt (lib.stringToCharacters input);
      encode =
        offset:
        let
          chunk = lib.sublist offset 3 bytes;
          at = i: if i < lib.length chunk then lib.elemAt chunk i else 0;
          bits = at 0 * 65536 + at 1 * 256 + at 2;
          digit = divisor: lib.elemAt alphabet (lib.mod (bits / divisor) 64);
        in
        digit 262144
        + digit 4096
        + (if lib.length chunk > 1 then digit 64 else "=")
        + (if lib.length chunk > 2 then digit 1 else "=");
    in
    assert lib.assertMsg (builtins.match "[ -~]*" input != null)
      "The OpenObserve root user's email and password must be printable ASCII to go in a Basic auth header";
    lib.concatMapStrings (i: encode (i * 3)) (lib.range 0 ((lib.length bytes + 2) / 3 - 1));
in
{
  flake.lib.openobserveCredentials =
    lib: services:
    let
      env = services.openobserve."openobserve".extraEnvironment;
    in
    rec {
      # The fallbacks are the ones services-flake starts OpenObserve with.
      email = env.ZO_ROOT_USER_EMAIL or "admin@services-flake.com";
      password = env.ZO_ROOT_USER_PASSWORD or "Admin1!@";
      basicAuth = toBase64 lib "${email}:${password}";
    };
}
