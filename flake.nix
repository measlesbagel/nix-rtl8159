{
  description = "RTL8159 PHY firmware for the in-kernel r8152 driver, packed from Realtek's r8152.c";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      forAllSystems =
        f: lib.genAttrs [ "x86_64-linux" "aarch64-linux" ] (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: {
        default = pkgs.callPackage ./package.nix { };
      });

      overlays.default = final: _: {
        rtl8159-firmware = final.callPackage ./package.nix { };
      };

      nixosModules.default = ./module.nix;

      checks = forAllSystems (
        pkgs:
        let
          host = lib.nixosSystem {
            modules = [
              self.nixosModules.default
              {
                nixpkgs.hostPlatform = pkgs.stdenv.hostPlatform.system;
                boot.kernelPackages = pkgs.linuxPackages_latest;
                hardware.rtl8159.enable = true;
                fileSystems."/" = {
                  device = "none";
                  fsType = "tmpfs";
                };
                boot.loader.grub.enable = false;
                system.stateVersion = lib.trivial.release;
              }
            ];
          };
        in
        {
          firmware = self.packages.${pkgs.stdenv.hostPlatform.system}.default;
          overlay = (pkgs.extend self.overlays.default).rtl8159-firmware;
          # Evaluating the toplevel runs the module's assertions without building a system;
          # building hardware.firmware verifies NixOS's firmware compression and buildEnv assembly.
          module =
            let
              fw = host.config.hardware.firmware;
              expected = "${
                self.packages.${pkgs.stdenv.hostPlatform.system}.default
              }/lib/firmware/rtl_nic/rtl8159-1.fw";
              compression = host.config.hardware.firmwareCompression;
              decompress =
                {
                  zstd = "zstd -dc ${fw}/lib/firmware/rtl_nic/rtl8159-1.fw.zst";
                  xz = "xz -dc ${fw}/lib/firmware/rtl_nic/rtl8159-1.fw.xz";
                  none = "cat ${fw}/lib/firmware/rtl_nic/rtl8159-1.fw";
                }
                .${compression};
            in
            pkgs.runCommand "rtl8159-module"
              {
                nativeBuildInputs =
                  lib.optional (compression == "zstd") pkgs.zstd ++ lib.optional (compression == "xz") pkgs.xz;
              }
              ''
                ${decompress} | cmp -s - ${expected}
                echo ${builtins.unsafeDiscardStringContext host.config.system.build.toplevel.drvPath} > $out
              '';
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
