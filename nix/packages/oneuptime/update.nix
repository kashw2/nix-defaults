_: {
  perSystem =
    { pkgs, ... }:
    {
      packages.oneuptime-update = pkgs.writeShellApplication {
        name = "oneuptime-update";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.git
          pkgs.gnugrep
          pkgs.gnused
          pkgs.jq
          pkgs.patch
        ];
        text = ''
          die() {
            echo "oneuptime-update: $*" >&2
            exit 1
          }

          nix() {
            command nix --extra-experimental-features 'nix-command flakes' "$@"
          }

          if [ $# -gt 1 ] || [[ "''${1:-}" == -* ]]; then
            die "usage: oneuptime-update [version]"
          fi

          root=$(git rev-parse --show-toplevel) || die "run this from a checkout of the repository"
          cd "$root"
          lib=nix/libs/oneuptime.nix
          packages=nix/packages/oneuptime
          [ -f "$lib" ] || die "$root has no $lib"

          version=''${1:-}
          if [ -z "$version" ]; then
            version=$(curl -fsSL https://api.github.com/repos/OneUptime/oneuptime/releases/latest | jq -er .tag_name) \
              || die "could not look up the latest release"
          fi
          [[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "'$version' is not a version"

          sri='sha256-[A-Za-z0-9+/]{43}='
          mapfile -t files < <(grep -lE "$sri" "$packages"/*.nix)
          [ "''${#files[@]}" -gt 0 ] || die "found no hashes in $packages"

          # Any failure puts every file back, so a half-finished update is never left behind.
          tmp=$(mktemp -d)
          cp --parents "$lib" "''${files[@]}" "$tmp"
          finish() {
            status=$?
            if [ "$status" -ne 0 ]; then
              for file in "$lib" "''${files[@]}"; do
                cat "$tmp/$file" > "$file"
              done
              echo "oneuptime-update: failed, restored the original files" >&2
            fi
            chmod -R u+w "$tmp"
            rm -rf "$tmp"
          }
          trap finish EXIT
          trap 'exit 130' INT TERM

          # Nix reuses a store path that matches a hash even when the version has moved on, so a
          # stale hash can pass unnoticed. Give each one a unique placeholder instead, and swap in
          # what Nix reports for it.
          count=0
          blank() {
            local file=$1 line
            while read -r line; do
              count=$((count + 1))
              sed -i -E "''${line}s#$sri#$(printf 'sha256-%042d0=' "$count")#" "$file"
            done < <(grep -nE "$sri" "$file" | cut -d: -f1)
          }

          fill() {
            local log=$tmp/build.log specified got
            nix build --no-link --keep-going "$@" 2>&1 | tee "$log" >&2 || true
            while read -r specified && read -r got; do
              sed -i "s#$specified#$got#" "$lib" "''${files[@]}"
            done < <(sed -nE "s#^.*(specified|got): *($sri).*#\2#p" "$log")
          }

          assert_filled() {
            if grep -nE 'sha256-0{30}' "$@" >&2; then
              die "Nix reported no hash for the lines above, see its output"
            fi
          }

          echo "Updating OneUptime to $version" >&2
          sed -i -E "s/^( *version = )\"[^\"]*\";/\1\"$version\";/" "$lib"
          grep -qF "version = \"$version\";" "$lib" || die "could not set the version in $lib"
          blank "$lib"
          fill .#oneuptime-app.src
          assert_filled "$lib"

          src=$(nix build --no-link --print-out-paths .#oneuptime-app.src)
          cp -r --no-preserve=mode "$src" "$tmp/src"
          patches=$(nix eval --raw .#oneuptime-app.patches --apply 'builtins.concatStringsSep "\n"')
          rejected=()
          while read -r patch; do
            if patch -d "$tmp/src" -p1 --batch --forward --dry-run < "$patch" >&2; then
              patch -d "$tmp/src" -p1 --batch --forward --silent < "$patch"
            else
              # Drop the store hash, leaving the name it has in ./patches.
              name=$(basename "$patch")
              rejected+=("''${name#*-}")
            fi
          done <<< "$patches"
          [ "''${#rejected[@]}" -eq 0 ] || die "these patches do not apply to $version: ''${rejected[*]}"

          installables=()
          for file in "''${files[@]}"; do
            blank "$file"
            installables+=(".#oneuptime-$(basename "$file" .nix)")
          done
          fill "''${installables[@]}"
          assert_filled "''${files[@]}"

          echo "OneUptime is at $version, with $count hashes refreshed. Review with git diff." >&2
        '';
        meta = {
          description = "Update OneUptime's version and every hash that follows from it";
          platforms = pkgs.lib.platforms.linux;
        };
      };
    };
}
