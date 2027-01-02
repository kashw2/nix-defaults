{ inputs, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      source = import ./_source.nix pkgs;
      inherit (source) version src;
    in
    {
      # The server, which is also the probe (`--role probe`), with its runner, host agent and
      # command-line interface. Upstream needs a newer Rust than our nixpkgs has.
      packages.oneuptime-server =
        inputs.nixpkgs-unstable.legacyPackages.${system}.rustPlatform.buildRustPackage
          {
            pname = "oneuptime-server";
            inherit version src;

            # Cargo still finds upstream's .cargo/config.toml above it.
            sourceRoot = "${src.name}/rust";
            cargoHash = "sha256-ecmlqJIB7rw1pFgIZR1d8FHv6bg/cxfQpkCSz/kLPEQ=";

            # Upstream pins its own OpenSSL and configures its own jemalloc.
            dontCargoUseSystemLibs = true;

            nativeBuildInputs = [
              pkgs.cmake
              pkgs.makeWrapper
              pkgs.perl
            ];

            # The runner only looks for this program where its image has it.
            postPatch = ''
              substituteInPlace crates/ou-js-step-sandbox/src/lib.rs \
                --replace-fail /usr/lib/oneuptime-runner/javascript-sandbox-no-network \
                  "$out/bin/javascript-sandbox-no-network"
            '';

            # Upstream's thin LTO with one codegen unit needs over 20 GB to link the server.
            env = {
              CARGO_PROFILE_RELEASE_LTO = "off";
              CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";
            };

            cargoBuildFlags = map (bin: "--bin=${bin}") [
              "oneuptime"
              "oneuptime-agent"
              "oneuptime-cli"
              "oneuptime-runner"
              "javascript-sandbox-no-network"
            ];

            # The tests need databases.
            doCheck = false;

            # Monitors and runbook steps shell out to these.
            postInstall = ''
              for program in oneuptime oneuptime-runner; do
                wrapProgram $out/bin/$program \
                  --set APP_VERSION ${version} \
                  --prefix PATH : ${
                    lib.makeBinPath [
                      pkgs.bash
                      pkgs.fping
                      pkgs.git
                      pkgs.iproute2
                      pkgs.iputils
                      pkgs.openssh
                      pkgs.tcpdump
                      pkgs.traceroute
                    ]
                  }
              done
            '';

            meta = source.meta // {
              mainProgram = "oneuptime";
            };
          };
    };
}
