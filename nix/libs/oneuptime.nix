{
  flake.lib.oneuptime = pkgs: rec {
    version = "18.7.6";

    src = pkgs.fetchFromGitHub {
      owner = "OneUptime";
      repo = "oneuptime";
      tag = version;
      hash = "sha256-gqjUg10qR8oEMPdtTlbCnl1nY56aNYto5l0kALdFWL8=";
    };

    meta = {
      homepage = "https://oneuptime.com";
      changelog = "https://github.com/OneUptime/oneuptime/releases/tag/${version}";
      license = pkgs.lib.licenses.asl20;
      platforms = pkgs.lib.platforms.unix;
    };
  };
}
