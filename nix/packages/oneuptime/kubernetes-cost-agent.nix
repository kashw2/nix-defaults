{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-kubernetes-cost-agent = pkgs.stdenvNoCC.mkDerivation {
        pname = "oneuptime-kubernetes-cost-agent";
        inherit (upstream) version;

        __structuredAttrs = true;

        nativeBuildInputs = [ pkgs.makeWrapper ];

        dontUnpack = true;

        installPhase = ''
          runHook preInstall

          makeWrapper ${self'.packages.oneuptime-rust}/bin/oneuptime-agent $out/bin/oneuptime-kubernetes-cost-agent \
            --add-flags --collector=k8s-cost

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "Agent that reports Kubernetes workload cost allocations to OneUptime";
          mainProgram = "oneuptime-kubernetes-cost-agent";
          platforms = pkgs.lib.platforms.linux;
        };
      };
    };
}
