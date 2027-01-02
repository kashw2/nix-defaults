{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-runner = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
        pname = "oneuptime-runner";
        inherit (upstream) version;

        __structuredAttrs = true;

        nativeBuildInputs = [ pkgs.makeWrapper ];

        dontUnpack = true;

        # Upstream's image also has a setuid launcher, which gives each JavaScript step a user
        # of its own. The store cannot hold one, so steps run as the runner's user.
        installPhase = ''
          runHook preInstall

          makeWrapper ${self'.packages.oneuptime-rust}/bin/oneuptime-runner $out/bin/oneuptime-runner \
            --set APP_VERSION ${finalAttrs.version} \
            --set-default PORT 3875 \
            --prefix PATH : ${
              # Runbook steps run under bash and ssh, it also supports code fixes which run under git
              pkgs.lib.makeBinPath [
                pkgs.bash
                pkgs.git
                pkgs.openssh
              ]
            }

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "OneUptime workflow and code-fix runner";
          mainProgram = "oneuptime-runner";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
