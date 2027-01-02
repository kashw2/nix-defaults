{ config, ... }:
{
  perSystem =
    { pkgs, self', ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      packages.oneuptime-kubernetes-log-tailer = pkgs.stdenvNoCC.mkDerivation {
        pname = "oneuptime-kubernetes-log-tailer";
        inherit (upstream) version;

        __structuredAttrs = true;

        nativeBuildInputs = [ pkgs.makeWrapper ];

        dontUnpack = true;

        installPhase = ''
          runHook preInstall

          makeWrapper ${self'.packages.oneuptime-rust}/bin/oneuptime-agent $out/bin/oneuptime-kubernetes-log-tailer \
            --add-flags --collector=k8s-logs

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "Agent that forwards Kubernetes pod logs to OneUptime via OTLP";
          mainProgram = "oneuptime-kubernetes-log-tailer";
          platforms = pkgs.lib.platforms.linux;
        };
      };
    };
}
