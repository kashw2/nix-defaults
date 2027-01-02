{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    {
      packages.oneuptime-app = pkgs.buildNpmPackage (finalAttrs: {
        pname = "oneuptime-app";
        inherit (config.flake.lib.oneuptime pkgs) version src;

        __structuredAttrs = true;

        sourceRoot = "${finalAttrs.src.name}/packages/App";

        nodejs = pkgs.nodejs_26;

        npmDepsHash = "sha256-TyDSebrKiLOOrsooSqwvEABrgWBYuy8NCkfIO90u6Jc=";

        nativeBuildInputs = [ pkgs.makeWrapper ];

        patches = [
          # The exceptions views only read Services by id, so RUM applications had no name.
          ./patches/rum-application-names.patch
          # Takes telemetry with no known key as ONEUPTIME_DEFAULT_INGESTION_KEY, when that is set.
          ./patches/default-ingestion-key.patch
          # Makes the API key named Default with ONEUPTIME_DEFAULT_API_KEY as its key, when that is set.
          ./patches/default-api-key.patch
          # Signs a local browser in as ONEUPTIME_AUTO_LOGIN_EMAIL, when that is set.
          ./patches/auto-login.patch
          # Lets requests from this machine do anything without signing in, when
          # ONEUPTIME_ALLOW_LOCAL_ACCESS is set.
          ./patches/local-access.patch
          # Adds the loopback allowance to the guard that the next patch turns on.
          ./patches/loopback-monitors.patch
          # Lets Data Observability read a database on this machine, when
          # DATA_OBSERVABILITY_ALLOW_LOOPBACK_DATABASES is set.
          ./patches/loopback-databases.patch
          # Draws calls from RUM applications on the service map, which only took Services as callers.
          ./patches/rum-service-map-callers.patch
        ];

        # The patches reach into Common, which sits outside sourceRoot: they apply from the
        # repository's root, and unpackPhase only makes sourceRoot writable.
        prePatch = ''
          cd ../..
          chmod -R u+w .
        '';

        postPatch = ''
          cd packages/App
        '';

        # Common and the six frontends are separate npm projects that depend on
        # each other by path, so each needs its own deps.
        preBuild = pkgs.lib.concatLines (
          pkgs.lib.mapAttrsToList
            (dir: deps: ''
              (
                cd ../${dir}
                # npmConfigHook requires both lockfiles to be identical, so take the
                # repaired one back out of the fetched deps.
                cp ${deps}/package-lock.json package-lock.json
                export npmDeps=${deps}
                npmConfigHook
              )
            '')
            (
              builtins.mapAttrs
                (
                  dir: hash:
                  pkgs.fetchNpmDeps {
                    name = "oneuptime-${pkgs.lib.toLower (baseNameOf dir)}-npm-deps-${finalAttrs.version}";
                    src = "${finalAttrs.src}/packages/${dir}";
                    # Upstream ships some of these lockfiles without `resolved`/`integrity` on a chunk of their entries, which cannot be fetched
                    nativeBuildInputs = [ pkgs.npm-lockfile-fix ];
                    preBuild = "npm-lockfile-fix package-lock.json";
                    inherit hash;
                  }
                )
                {
                  "Common" = "sha256-eOSvmtZxmPc39LJfLnBNrQ5rrYHEowV2UR9XBlYRDBA=";
                  "App/FeatureSet/Accounts" = "sha256-ls+Y6V2kpSUCQvn8A7WVt4sFKx4puPnFVkBPWFFoFrA=";
                  "App/FeatureSet/AdminDashboard" = "sha256-qmn2HG0+VvC7A9s+otEXVJCg92on5/KQOPjVqU3PCp8=";
                  "App/FeatureSet/BrowserRecorder" = "sha256-uCBKC5UoERvFHA0TkSgvEuxT3ISZ1qe52GYXNjEfuEI=";
                  "App/FeatureSet/Dashboard" = "sha256-fLp38NVIWVBeKi60ng8DpQuu8tVe4G9MGfhJEllD6ns=";
                  "App/FeatureSet/PublicDashboard" = "sha256-gTduh2gb946u4+wZAIFaskYibE2oXUcbwRzWnBz5GSE=";
                  "App/FeatureSet/StatusPage" = "sha256-6FHeE5k4t+5aREwWu28ulmOhQ/JwxrUROB8hM0tMt4c=";
                }
            )
        );

        npmBuildScript = "build-frontends:prod";

        # The Dashboard service worker bakes both into its cache key at build time,
        # falling back to md5(Date.now()), which would make $out unreproducible.
        env = {
          GIT_SHA = finalAttrs.version;
          APP_VERSION = finalAttrs.version;
        };

        postBuild = ''
          # The same generator stamps a wall-clock timestamp nothing reads.
          sed -i 's/^ \* Generated at: .*/ * Generated at: (reproducible build)/' \
            FeatureSet/Dashboard/public/sw.js

          # Read at runtime by the docs and the API reference.
          node ../Common/Scripts/build-mermaid-browser.js
          npm run build-docs-css
        '';

        installPhase = ''
          runHook preInstall

          install -d $out/lib/oneuptime
          cp -a ../Common $out/lib/oneuptime/Common
          cp -a . $out/lib/oneuptime/App

          # The install scripts the app serves at /install. Copied without their modes, as
          # patchShebangs would point executable ones at this machine's store.
          for dir in agents HelmChart/AirGap HelmChart/Public packages/{CLI,Probe,Runner}/Install; do
            install -d "$out/lib/oneuptime/$(dirname "$dir")"
            cp -r --no-preserve=mode "../../$dir" "$out/lib/oneuptime/$dir"
          done
          substituteInPlace $out/lib/oneuptime/App/FeatureSet/Install/Config.ts \
            --replace-fail '"/usr/src"' "\"$out/lib/oneuptime\""

          # Some FeatureSets and Common resolve views, assets and docs against the Docker image's WORKDIR rather than their own location.
          find $out/lib/oneuptime -type f \( -name '*.ts' -o -name '*.ejs' \) \
            -not -path '*/node_modules/*' -not -path '*/Tests/*' \
            -exec sed -i \
              "s#/usr/src/app#$out/lib/oneuptime/App#g; s#/usr/src/Common#$out/lib/oneuptime/Common#g" {} +

          makeWrapper ${pkgs.lib.getExe pkgs.nodejs_26} $out/bin/oneuptime-app \
            --chdir $out/lib/oneuptime/App \
            --add-flags "--no-node-snapshot --require ts-node/register $out/lib/oneuptime/App/Index.ts" \
            --set TS_NODE_TRANSPILE_ONLY 1 \
            --set PRODUCTION true \
            --set APP_VERSION ${finalAttrs.version}

          makeWrapper ${pkgs.lib.getExe pkgs.nodejs_26} $out/bin/oneuptime-app-migrate \
            --chdir $out/lib/oneuptime/App \
            --add-flags "--no-node-snapshot --require ts-node/register $out/lib/oneuptime/App/Migrate.ts" \
            --set TS_NODE_TRANSPILE_ONLY 1 \
            --set PRODUCTION true \
            --set APP_VERSION ${finalAttrs.version}

          runHook postInstall
        '';

        meta = (config.flake.lib.oneuptime pkgs).meta // {
          description = "OneUptime app monolith — dashboard, API, workers and telemetry ingestion";
          mainProgram = "oneuptime-app";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
