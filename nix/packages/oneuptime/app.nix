{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-app = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
        pname = "oneuptime-app";
        inherit (upstream) version;

        __structuredAttrs = true;

        nativeBuildInputs = [ pkgs.makeWrapper ];

        dontUnpack = true;

        # Given `migrate`, it runs the migrations instead of serving.
        installPhase = ''
          runHook preInstall

          makeWrapper ${self'.packages.oneuptime-rust}/bin/oneuptime $out/bin/oneuptime-app \
            --set ONEUPTIME_FILES_ROOT ${self'.packages.oneuptime-frontends}/lib/oneuptime \
            --set APP_VERSION ${finalAttrs.version} \
            --set-default PORT 3002

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "OneUptime app monolith — dashboard, API, workers and telemetry ingestion";
          mainProgram = "oneuptime-app";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
