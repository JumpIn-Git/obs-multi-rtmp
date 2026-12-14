{
  description = "obs-multi-rtmp — OBS Studio multi-destination streaming plugin (with TikTok support), built from local sources for Nix";

  # Pinned to the nixpkgs this was developed/tested against (OBS 33.0.3,
  # Qt 6.12, ffmpeg 9.0.2). This plugin requires OBS >= 32.2.1.
  # Most likely save to follow to system nixpkgs, but will rebuild on every update
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884";

  outputs = {
    self,
    nixpkgs,
  }: let
    systems = ["x86_64-linux" "aarch64-linux"];
    forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
  in {
    packages = forAllSystems (pkgs: {
      default = pkgs.callPackage ./nix/package.nix {};
    });

    devShells = forAllSystems (
      pkgs: let
        plugin = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
      in
        pkgs.mkShell {
          name = "obs-multi-rtmp-dev";
          packages = with pkgs; [
            cmake
            ninja
            pkg-config
            # The plugin under development, so its build inputs (and the
            # generated qrcodegencpp.pc shim dir) are exposed to the shell.
            plugin.qrcodegencppPc
          ];
          inputsFrom = [plugin];
          shellHook = ''
            # mkShell does not add buildInputs to CMAKE_PREFIX_PATH /
            # PKG_CONFIG_PATH the way stdenv does; wire them up by hand so a
            # manual `cmake -S . -B build` works in this shell.
            _obs_multi_rtmp_prefixes=(
              "${pkgs.obs-studio}"
              "${pkgs.kdePackages.qtbase.dev}"
              "${pkgs.kdePackages.qtbase.out}"
              "${pkgs.ffmpeg.dev}"
              "${pkgs.curl.dev}"
              "${pkgs.zlib.dev}"
              "${pkgs.simde}"
              "${pkgs.qrcodegencpp}"
              "${pkgs.libGL.dev}"
              "${pkgs.mesa}"
            )
            export CMAKE_PREFIX_PATH="$(IFS=:; echo "''${_obs_multi_rtmp_prefixes[*]}")''${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
            export PKG_CONFIG_PATH="${plugin.qrcodegencppPc}/lib/pkgconfig:${pkgs.ffmpeg.dev}/lib/pkgconfig:${pkgs.curl.dev}/lib/pkgconfig:${pkgs.zlib.dev}/share/pkgconfig:${pkgs.kdePackages.qtbase.out}/lib/pkgconfig:${pkgs.obs-studio}/lib/pkgconfig:${pkgs.simde}/lib/pkgconfig''${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
            echo "obs-multi-rtmp dev shell -- try:"
            echo "  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_QT=ON -DENABLE_FRONTEND_API=ON"
            echo "  cmake --build build"
          '';
        }
    );
  };
}
