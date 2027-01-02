{ config, inputs, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
      # Upstream builds with Rust 1.100, which is newer than our nixpkgs has.
      inherit (inputs.nixpkgs-unstable.legacyPackages.${system}) rustPlatform;
    in
    {
      # Every OneUptime program, compiled once. The other packages wrap the ones they need.
      packages.oneuptime-rust = rustPlatform.buildRustPackage (finalAttrs: {
        pname = "oneuptime-rust";
        inherit (upstream) version;
        src = upstream.patchedSrc;

        __structuredAttrs = true;

        # Not the root, yet Cargo still finds upstream's .cargo/config.toml above it, which
        # holds the allocator's settings.
        sourceRoot = "${finalAttrs.src.name}/rust";

        # From the unpatched source, so that editing a patch does not fetch these again.
        cargoDeps = rustPlatform.fetchCargoVendor {
          name = "oneuptime-${finalAttrs.version}-vendor";
          inherit (upstream) src;
          sourceRoot = "${upstream.src.name}/rust";
          hash = "sha256-ecmlqJIB7rw1pFgIZR1d8FHv6bg/cxfQpkCSz/kLPEQ=";
        };

        # Upstream pins its own OpenSSL and configures its own jemalloc.
        dontCargoUseSystemLibs = true;

        nativeBuildInputs = [
          pkgs.cmake
          pkgs.perl
        ];

        # The runner only looks for this program where its image has it.
        postPatch = ''
          substituteInPlace crates/ou-js-step-sandbox/src/lib.rs \
            --replace-fail /usr/lib/oneuptime-runner/javascript-sandbox-no-network \
              "$out/bin/javascript-sandbox-no-network"
        '';

        # Upstream's thin LTO with one codegen unit needs over 20 GB to link the server, for
        # speed and size that local development does not need.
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

        meta = upstream.meta // {
          description = "OneUptime server, probe, runner, agent and command-line interface";
          mainProgram = "oneuptime";
        };
      });
    };
}
