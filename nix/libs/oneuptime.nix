{
  flake.lib.oneuptime = pkgs: rec {
    version = "19.2.0";

    src = pkgs.fetchFromGitHub {
      owner = "OneUptime";
      repo = "oneuptime";
      tag = version;
      hash = "sha256-ldSg4cB5NpE1qJr8ESP5rFH2l+lOALk/dJEbnn5LVpo=";
    };

    # Patched once for both the Rust workspace and the frontends, as a patch can touch both.
    patchedSrc = pkgs.applyPatches {
      name = "oneuptime-${version}-patched";
      inherit src;

      patches = [
        # The exceptions views only read Services by id, so RUM applications had no name.
        ../packages/oneuptime/patches/rum-application-names.patch
        # Local development without a login or key. Each part is off until its variable is set:
        # - ONEUPTIME_DEFAULT_INGESTION_KEY takes telemetry with no known key as sent with this one.
        # - ONEUPTIME_DEFAULT_API_KEY is the key given to the API key named Default.
        # - ONEUPTIME_AUTO_LOGIN_EMAIL signs a browser on this machine in as this account.
        # - ONEUPTIME_ALLOW_LOCAL_ACCESS lets requests from this machine do anything.
        ../packages/oneuptime/patches/local-access.patch
        # Lets HTTP monitors reach loopback, when PROBE_ALLOW_LOOPBACK_MONITORS is "true".
        ../packages/oneuptime/patches/loopback-monitors.patch
        # Lets Data Observability read a database on this machine, when
        # DATA_OBSERVABILITY_ALLOW_LOOPBACK_DATABASES is set.
        ../packages/oneuptime/patches/loopback-databases.patch
        # Draws calls from RUM applications on the service map, which only took Services as callers.
        ../packages/oneuptime/patches/rum-service-map-callers.patch
      ];
    };

    meta = {
      homepage = "https://oneuptime.com";
      changelog = "https://github.com/OneUptime/oneuptime/releases/tag/${version}";
      license = pkgs.lib.licenses.asl20;
      platforms = pkgs.lib.platforms.unix;
    };
  };
}
