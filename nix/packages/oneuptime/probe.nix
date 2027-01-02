{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-probe = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
        pname = "oneuptime-probe";
        inherit (upstream) version;

        __structuredAttrs = true;

        nativeBuildInputs = [ pkgs.makeWrapper ];

        dontUnpack = true;

        # Synthetic monitors need upstream's browser runner, a separate program since 19,
        # at PROBE_BROWSER_RUNNER_URL.
        installPhase = ''
          runHook preInstall

          makeWrapper ${self'.packages.oneuptime-rust}/bin/oneuptime $out/bin/oneuptime-probe \
            --add-flags "--role probe" \
            --set APP_VERSION ${finalAttrs.version} \
            --set-default PORT 3874 \
            --prefix PATH : ${
              # Monitors, network scans and packet captures shell out to these
              pkgs.lib.makeBinPath [
                pkgs.fping
                pkgs.iproute2
                pkgs.iputils
                pkgs.tcpdump
                pkgs.traceroute
              ]
            }

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "OneUptime network monitoring probe";
          mainProgram = "oneuptime-probe";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
