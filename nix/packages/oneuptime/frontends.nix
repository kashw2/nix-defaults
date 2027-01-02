{ config, ... }:
{
  perSystem =
    { pkgs, ... }:
    let
      upstream = config.flake.lib.oneuptime pkgs;
    in
    {
      # The files the app serves, laid out as in upstream's image.
      packages.oneuptime-frontends = pkgs.buildNpmPackage (finalAttrs: {
        pname = "oneuptime-frontends";
        inherit (upstream) version;
        src = upstream.patchedSrc;

        __structuredAttrs = true;

        sourceRoot = "${finalAttrs.src.name}/packages/App";

        nodejs = pkgs.nodejs_26;

        # From the unpatched source, so that editing a patch does not fetch these again.
        npmDeps = pkgs.fetchNpmDeps {
          name = "oneuptime-app-npm-deps-${finalAttrs.version}";
          src = "${upstream.src}/packages/App";
          hash = "sha256-xWu15h89M21b+rHSjBghnYbSJHVPT0KDmPzGJZa9+PM=";
        };

        # unpackPhase only makes sourceRoot writable, and Common sits outside it.
        postPatch = ''
          chmod -R u+w ..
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
                    src = "${upstream.src}/packages/${dir}";
                    # Upstream ships some of these lockfiles without `resolved`/`integrity` on a chunk of their entries, which cannot be fetched
                    nativeBuildInputs = [ pkgs.npm-lockfile-fix ];
                    preBuild = "npm-lockfile-fix package-lock.json";
                    inherit hash;
                  }
                )
                {
                  "Common" = "sha256-o77a2Q+eOUkN0i1JNuLs5EuoPdofOHT8uPgvUcovO90=";
                  "App/FeatureSet/Accounts" = "sha256-jHVT6D3jDAWJ6waaWENzfxUrGrCAmQsQKflqPAqVgQk=";
                  "App/FeatureSet/AdminDashboard" = "sha256-aaPNh5A9URekzboxD7he5b2SBZlhrmZg86rqHI/XCZg=";
                  "App/FeatureSet/BrowserRecorder" = "sha256-Lmc4EHvKVyCBk9f29B7uXJhilkOoxkYtkYS6ciHCnNs=";
                  "App/FeatureSet/Dashboard" = "sha256-A+z1yF2KOjX/vImGzhQk7fFJbJFdLUvme85Z0rvsGYQ=";
                  "App/FeatureSet/PublicDashboard" = "sha256-zjWc1SMejO9McfxJJzY/R3zh+/al+Kt3KJkEOE/UMoU=";
                  "App/FeatureSet/StatusPage" = "sha256-oe2U/D1pZRdaypfZA/5It+lBh3e//5s7KqTB5AZIBow=";
                }
            )
        );

        npmBuildScript = "build-frontends:prod";

        env = {
          PRODUCTION = "true";
          PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
          # The Dashboard service worker bakes both into its cache key at build time,
          # falling back to md5(Date.now()), which would make $out unreproducible.
          GIT_SHA = finalAttrs.version;
          APP_VERSION = finalAttrs.version;
        };

        # The steps of upstream's rust/Dockerfile.app that follow the frontends.
        postBuild = ''
          # The same generator stamps a wall-clock timestamp nothing reads.
          sed -i 's/^ \* Generated at: .*/ * Generated at: (reproducible build)/' \
            FeatureSet/Dashboard/public/sw.js

          node ../Common/Scripts/build-mermaid-browser.js
          npm run build-docs-css
          node ../Common/UI/esbuild-precompress.js --write \
            ../Common/Static/{Vendor,Brand} \
            ../Common/build/mermaid-browser \
            FeatureSet/BrowserRecorder/public/dist \
            FeatureSet/Docs/{Static,build/tailwind} \
            FeatureSet/APIReference/build/tailwind

          # Writes the pages the app fills in per request, and the docs' sidebar.
          cp ../../rust/crates/ou-app/frontend/render-pages.js .
          node -r ts-node/register/transpile-only render-pages.js "$PWD"
        '';

        # Copied without their modes, as patchShebangs would point the install scripts that
        # the app serves at this machine's store.
        installPhase = ''
          runHook preInstall

          root=$out/lib/oneuptime

          for path in \
            {Accounts,AdminDashboard,Dashboard,PublicDashboard,StatusPage}/{public,views} \
            BrowserRecorder/public \
            Docs/{Content,Locales,Static,build,nav.json} \
            APIReference/{Locales,Static,build}; do
            install -d "$root/app/FeatureSet/$(dirname "$path")"
            cp -r --no-preserve=mode "FeatureSet/$path" "$root/app/FeatureSet/$path"
          done

          install -d $root/Common/build
          cp -r --no-preserve=mode ../Common/Static $root/Common/Static
          cp -r --no-preserve=mode ../Common/build/mermaid-browser $root/Common/build/mermaid-browser

          for path in agents HelmChart/{AirGap,Public} Install LICENSE NOTICE; do
            install -d "$root/$(dirname "$path")"
            cp -r --no-preserve=mode "../../$path" "$root/$path"
          done

          runHook postInstall
        '';

        meta = upstream.meta // {
          description = "OneUptime web frontends, docs and install scripts, for its app to serve";
          platforms = pkgs.lib.platforms.linux;
        };
      });
    };
}
