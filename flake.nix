{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    kmonad.url = "github:kmonad/kmonad?dir=nix";
    keymasq.url = "github:nyrda/keymasq";
    harvest-front-page = { url = "github:rskew/harvest-front-page"; flake = false; };
    harvest-admin-app.url = "git+ssh://git@github.com/rskew/greengrocer-admin-app.git";
    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs";
    meetthecandidatesmtalexander = { url = "github:rskew/meetthecandidatesmtalexander.com.au"; flake = false; };
    touch-synth = { url = "github:rskew/touch-synth"; flake = false; };
    musnix  = { url = "github:musnix/musnix"; };
    autofarm.url = "github:rskew/autofarm";
    autofarm2.url = "git+ssh://git@github.com/rskew/autofarm2.git";
    gardenos.url = "git+ssh://git@github.com/rskew/gardenos.git";
  };
  outputs =
    { self,
      nixpkgs,
      kmonad,
      keymasq,
      harvest-front-page,
      harvest-admin-app,
      agenix,
      meetthecandidatesmtalexander,
      touch-synth,
      musnix,
      autofarm,
      autofarm2,
      gardenos,
    }:
    let
      pkgs = import nixpkgs {
          system = "x86_64-linux";
          config.allowUnfree = true;
      };
      jumpBoxIp = "45.124.54.206";
      jumpBoxKnownHostsLine = "45.124.54.206 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBBiOw+sB106FeeF6wp52n5FQt3s+8zOmCRZHcvhUsq3";
      vpsManagementPubkey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMP6vikXvdj0wt9/WFCceeOPwimT1LqQcEItLXPTq7ye rowan@rowan-yoga-260-keenbean"; # id_ed25519_mammoth.pub
      pubkeyToDeployToVps = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINyNsCdnk/Q9H9OWakN0llCHbgb4RTB0f2na54XEy6FW rowan@rowan-p14"; # id_to_deploy_to_servers1.pub
      shedPowerMonitorDeviceSymlink = "vedirect-usb";
      shedPowerMonitor = import ./applications/shed-power-monitor { inherit pkgs; device_path = "/dev/${shedPowerMonitorDeviceSymlink}"; };

      # The one switch for push-to-talk dictation on the p14. It turns on the
      # nvidia driver, builds a CUDA sherpa-onnx and runs the streaming model
      # warm. Off means no dictation, none of that is fetched, built or
      # evaluated, and the machine stays free-software-only.
      #
      # GPU or nothing: the 0.6B NeMo models decode at 3x real time on this CPU,
      # and whisper base.en, which could keep up there, mangled domain words
      # ("sync prod UAT" -> "SyncProGUAT") and cannot stream. Dictation is the
      # only job the T500 has.
      gpuDictation = true;

      terminalEnv = { pkgs, lib, config, ...}:
        let
          pythonEnv = pkgs.python3.withPackages (ps: with ps; [
            ipython pandas matplotlib seaborn pyyaml
            boto3 tqdm duckdb requests
          ]);
          batman = pkgs.fishPlugins.buildFishPlugin {
            pname = "batman";
            version = "hello";
            src = pkgs.fetchFromGitHub {
              owner = "oh-my-fish";
              repo = "theme-batman";
              rev = "2a76bd81f4805debd7f137cb98828bff34570562";
              sha256 = "Ko4w9tMnIi17db174FzW44LgUdui/bUzPFEHEHv//t4=";
            };
          };
          vim-with-custom-rc = pkgs.vim-full.customize {
            vimrcConfig = {
              customRC = ''
                filetype plugin indent on
                syntax on
                set number relativenumber
                set tabstop=4
                set softtabstop=4
                set expandtab
                set shiftwidth=4
                set smarttab
                set clipboard=unnamed
                set noerrorbells
                set vb t_vb=
                colorscheme torte
              '';
            };
          };
        in {
          options.terminalEnv.promptName = lib.mkOption {
            type = lib.types.str;
            default = config.networking.hostName;
            description = "Machine name shown at the start of the fish prompt.";
          };
          # Batman only shows the hostname over SSH; prefix it always. The
          # wrapper restores $status so batman still colours failed commands.
          config.programs.fish.interactiveShellInit = ''
            source ${batman}/share/fish/vendor_functions.d/fish_prompt.fish
            functions --copy fish_prompt __batman_fish_prompt
            function __set_status; return $argv[1]; end
            function fish_prompt
              set -l last_status $status
              echo -n (set_color 888)"${config.terminalEnv.promptName}"(set_color normal)" "
              __set_status $last_status
              __batman_fish_prompt
            end
          '';
          config.environment.systemPackages = with pkgs; [
            git
            ripgrep # for project-wide search in emacs
            fzf # for reverse history search in fish shell
            wget
            bat
            tree
            zip
            unzip
            nmap
            gnupg
            sl
            btop
            file
            iotop
            jq
            pythonEnv
            kitty
            xclip
            vim-with-custom-rc
            broot
            zellij
            pgbackrest
            agenix.packages.${system}.agenix
            rclone
            restic
            awscli2
            bashmount
            docker
            pgcli
            gh
            nettools
            pkgs.fishPlugins.fzf
            batman
            nushell
            timg
            csvlens
            duckdb
            nix-tree
            yazi
            # LazyVim; config in dotfiles/.config/nvim. gcc builds treesitter
            # parsers, fd/lazygit back its pickers and git UI.
            neovim
            gcc
            fd
            lazygit
          ];
        };
      graphicalPkgs = { pkgs, ...}: {
        environment.systemPackages = with pkgs; [
          firefox
          chromium
          vlc
          pulsemixer
          libreoffice
          simplescreenrecorder
          libnotify
          wdisplays
        ];
      };

      audioSystemConfig = { pkgs, lib, ...}:
        let
          setEpp = pkgs.writeShellScript "set-epp" ''
            for c in /sys/devices/system/cpu/cpu*/cpufreq; do
              echo powersave > "$c/scaling_governor"
              echo "$1" > "$c/energy_performance_preference"
            done
          '';
        in {
        imports = [ musnix.nixosModules.musnix ];
        musnix.enable = true;
        musnix.kernel.realtime = true;
        # i915 can't be built with PREEMPT_RT (still true in 7.2), so without
        # this the Tiger Lake iGPU has no driver and niri hangs at login. xe
        # needs forcing onto it since TGL isn't officially supported.
        boot.kernelParams = [ "xe.force_probe=9a49" "i915.force_probe=!9a49" ];
        # xe misreads TGL's frequency table and caps the GPU at RPe (400MHz),
        # and SLPC never ramps above min_freq under load either, so pin both
        # to RP0 (1300). The GPU still drops to RC6 when idle.
        services.udev.extraRules = ''
          ACTION=="bind", SUBSYSTEM=="pci", DRIVER=="xe", ATTR{tile0/gt0/freq0/max_freq}="1300", ATTR{tile0/gt0/freq0/min_freq}="1300"
          SUBSYSTEM=="power_supply", KERNEL=="AC", ATTR{online}=="1", RUN+="${setEpp} performance"
          SUBSYSTEM=="power_supply", KERNEL=="AC", ATTR{online}=="0", RUN+="${setEpp} balance_performance"
        '';
        # musnix pins the "performance" governor, which holds idle cores at max
        # turbo and eats the package power budget, PL1-throttling the iGPU to
        # ~550MHz. powersave + EPP performance ramps busy cores just as fast.
        powerManagement.cpuFreqGovernor = lib.mkForce null;
        musnix.rtcqs.enable = true;
        musnix.soundcardPciId = "00:1f.3";
        services.pipewire = {
          enable = true;
          pulse.enable = true;
          jack.enable = true;
          alsa.enable = true;
          alsa.support32Bit = true;
        };
        services.pipewire.extraConfig.pipewire = {
          "10-things" = {
            "context.properties" = {
              "default.clock.quantum" = 128;
              "module.x11.bell" = false;
            };
          };
        };
        environment.systemPackages = with pkgs; [
          qjackctl a2jmidid
        ];
      };

      musicPkgs = { pkgs, ...}: {
        environment.systemPackages = with pkgs; [
          giada guitarix
          lmms seq66
        ];
      };

      windowManager = { pkgs, ...}:
        let
          # Focus Mode: prompts before leaving the focus workspace, timed
          # detours, waybar countdown. Wired up in the niri and waybar
          # dotfiles (daemon via spawn-at-startup, guarded workspace binds).
          focus-mode = pkgs.writers.writePython3Bin "focus-mode" { } (builtins.readFile ./scripts/focus-mode.py);
          # Workspace binds run on every keypress, so skip Python's ~35ms
          # startup when no session is active.
          focus-mode-guard = pkgs.writeShellScriptBin "focus-mode-guard" ''
            [ -e "''${XDG_RUNTIME_DIR:-/tmp}/focus-mode/state.json" ] || exec niri msg action "$@"
            exec ${focus-mode}/bin/focus-mode guard "$@"
          '';
        in {
        programs.niri.enable = true;
        environment.systemPackages = with pkgs; [
          focus-mode focus-mode-guard
          fuzzel mako
          waybar
          wl-clipboard
          wlr-randr
          swaylock swayidle swaybg
          brightnessctl
          networkmanagerapplet
          xwayland-satellite
          nautilus
        ];
        xdg.portal = {
          enable = true;
          config = {
            common = {
              default = "wlr";
            };
          };
          wlr.enable = true;
          #wlr.settings.screencast = {
          #  output_name = "eDP-1";
          #  chooser_type = "simple";
          #  chooser_cmd = "${pkgs.slurp}/bin/slurp -f %o -or";
          #};
        };
      };

      secondTailnetViaContainer = { networkInterface }: { pkgs, ... }: {
        # SSH to machines on a second tailnet by ProxyJumping via a container
        networking.nat.enable = true;
        networking.nat.internalInterfaces = ["ve-+"];
        networking.nat.externalInterface = networkInterface;
        networking.networkmanager.unmanaged = [ "interface-name:ve-*" ];
        containers.tailscaled = {
          autoStart = true;
          enableTun = true;
          privateNetwork = true;
          hostAddress = "192.168.100.10";
          localAddress = "192.168.100.11";
          config = { ... }: {
            services.tailscale.enable = true;
            services.openssh.enable = true;
            services.openssh.settings.PermitRootLogin = "yes";
          };
        };
      };

      # Bluetooth gamepad driving herdr. Mapping lives in dotfiles/.config/keymasq,
      # symlinked in as whole directories: keymasq rewrites config with os.replace(),
      # which would clobber per-file symlinks. Scoped to herdr by using keycodes
      # nothing else binds (F13-F15) rather than by gating on focus.
      gamepadControl = { pkgs, ... }: let
        deviceSubPath = "input/gamepad";
        rumble = import ./applications/rumble.nix {
          inherit pkgs;
          devicePath = "/dev/${deviceSubPath}";
        };
        # Everything from here to streamServer is inert while gpuDictation is
        # false: nix never forces a let binding nothing refers to.
        #
        # A second instance of the system's nixpkgs, with CUDA and unfree scoped
        # to it so they never widen what the host itself accepts. cudaSupport is
        # set set-wide rather than by overriding onnxruntime because that is how
        # cache.nixos-cuda.org builds it; an override hashes differently and
        # misses the cache, and onnxruntime is then most of a day's build. The
        # cache does not build every nixos-unstable commit, so a nixpkgs bump
        # should land on one its channel-unstable jobset built onnxruntime for.
        asrPkgs = import nixpkgs {
          system = "x86_64-linux";
          config = { allowUnfree = true; cudaSupport = true; };
        };
        # 1.13.5+ for the NeMo streaming greedy-search fix (see
        # asr-stream-server.py); nixpkgs packages 1.13.8.
        sherpaOnnx = asrPkgs.sherpa-onnx;
        # The int8 unified 0.6B, in its non-streaming mode: same weights the CPU
        # measurement used, one whole clip in, one transcript out. Its CUDA run
        # is not all-GPU either (see streamModelFiles), but one pass per clip
        # hides that. sha256 is the release asset digest github publishes, so
        # pinning it cost no download.
        parakeetArchive = asrPkgs.fetchurl {
          url = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-parakeet-unified-en-0.6b-int8-non-streaming.tar.bz2";
          sha256 = "99f63605b3a85a54c250c0869670a687b7d6598a47bf2421515e1f839a76e150";
        };
        parakeetModel = asrPkgs.runCommand "parakeet-unified-en-0.6b" { } ''
          mkdir -p $out
          tar xjf ${parakeetArchive} --strip-components=1 -C $out
        '';
        parakeetPort = 8379;
        sherpaServer = name: script: args: asrPkgs.writeShellApplication {
          inherit name;
          runtimeInputs = [ (asrPkgs.python3.withPackages (ps: [ ps.numpy ])) ];
          # The python bindings are a separate output holding the sherpa_onnx
          # package. LD_LIBRARY_PATH is belt and braces: the extension module in
          # that output is not guaranteed to carry an rpath back to the shared
          # libraries in $out.
          text = ''
            export PYTHONPATH="${sherpaOnnx.python}''${PYTHONPATH:+:$PYTHONPATH}"
            export LD_LIBRARY_PATH="${sherpaOnnx}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
            exec python3 ${script} ${args} --provider cuda "$@"
          '';
        };
        # Whole-clip only, so no longer what push-to-talk uses. Kept installed,
        # not running, as the offline reference for eval-transcribe.py - the
        # T500's 4GB cannot hold it beside the streaming model.
        parakeetServer = sherpaServer "parakeet-server" ./scripts/parakeet-server.py
          "--model ${parakeetModel} --port ${toString parakeetPort}";

        # Cache-aware streaming - the encoder carries state between 560ms chunks
        # instead of re-reading its left context - which is what lets text be
        # typed while the trigger is held. fp32, because the int8 build's
        # DynamicQuantizeLinear and ConvInteger have no CUDA kernels and fall
        # back to the CPU on every chunk. Gathered into one directory because
        # encoder.onnx finds its 2.4GB of weights as encoder.data beside it.
        streamModelFiles = {
          "encoder.onnx" = "9af6849f4f4fbd033469998e7c80bf5f1ac5800e230f20f0ca4b7482a524a7e3";
          "encoder.data" = "44f65771e1570546f61106b3d0c604a60b398d061476fda8042bb05432601bd4";
          "decoder.onnx" = "17614cc0415d49daefd63cd91cb3415af046fa5a487c2049def68f51a667d6fe";
          "joiner.onnx" = "d4ef2398e4b19cb166c0c12f03cb20333e4d359d63c5fd8cf965c0649c1d0d03";
          "tokens.txt" = "dc0b4584ab2e4ddbf888425c076c61b736e7356a015250db7d307e6f1a8188ff";
        };
        streamModel = asrPkgs.runCommand "nemotron-speech-streaming-en-0.6b-560ms" { } ''
          mkdir -p $out
          ${asrPkgs.lib.concatStrings (asrPkgs.lib.mapAttrsToList (name: sha256: ''
            cp ${asrPkgs.fetchurl {
              url = "https://huggingface.co/csukuangfj2/sherpa-onnx-nemotron-speech-streaming-en-0.6b-560ms-2026-04-25/resolve/d655d5f6c5e6a01525a0c905e548facbb1feba5e/${name}";
              inherit sha256;
            }} $out/${name}
          '') streamModelFiles)}
        '';
        streamPort = 8380;
        streamServer = sherpaServer "asr-stream-server" ./scripts/asr-stream-server.py
          "--model ${streamModel} --port ${toString streamPort}";

        pushToTalk = pkgs.writeShellApplication {
          name = "push-to-talk";
          runtimeInputs = [
            pkgs.pipewire        # pw-record
            pkgs.coreutils
            pkgs.netcat-openbsd   # nc -N, to half-close when the recording ends
            pkgs.sox              # the streamed raw PCM back into a wav for eval
            rumble
            keymasq.packages.x86_64-linux.default   # keymasq type
          ];
          text = builtins.replaceStrings
            [ "@port@" ]
            [ (toString streamPort) ]
            (builtins.readFile ./scripts/push-to-talk.sh);
        };

        # Joins a Meet as a guest and transcribes it per speaker through the
        # same warm server. Chromium only: the full browser set is 1GB+.
        meetBot = pkgs.writeShellApplication {
          name = "meet-bot";
          runtimeInputs = [
            (pkgs.python3.withPackages (ps: [ ps.playwright ps.playwright-stealth ]))
            pkgs.xvfb       # the bot's own X screen
            pkgs.xdotool    # real pointer and keys on it
          ];
          text = ''
            export PLAYWRIGHT_BROWSERS_PATH=${pkgs.playwright-driver.browsers.override {
              withFirefox = false; withWebkit = false; withFfmpeg = false;
            }}
            export PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS=true
            exec python3 ${./scripts/meet-bot.py} --port ${toString streamPort} "$@"
          '';
        };
      in {
        imports = [ keymasq.nixosModules.default ];

        hardware.bluetooth.enable = true;
        hardware.bluetooth.powerOnBoot = true;
        services.blueman.enable = true;
        # rumble writes force-feedback to the physical pad, but keymasq's
        # 99-keymasq-hide-grabbed.rules deliberately resets grabbed pads to
        # root:root 0600 and runs `setfacl -b`, wiping the uaccess ACL logind
        # grants. This file sorts after that one, so this RUN re-grants access
        # last. Hiding still works: keymasq holds the EVIOCGRAB, so reads here
        # return nothing - this only allows opening the device to write to it.
        services.udev.extraRules = ''
          SUBSYSTEM=="input", KERNEL=="event*", \
            ATTRS{id/vendor}=="054c", \
            ATTRS{id/product}=="09cc", \
            ATTRS{name}=="Wireless Controller", \
            SYMLINK+="${deviceSubPath}", TAG+="uaccess", \
            RUN+="${pkgs.acl}/bin/setfacl -m u:rowan:rw /dev/input/%k"
        '';
        environment.systemPackages = [ rumble ]
          ++ pkgs.lib.optionals gpuDictation [ pushToTalk parakeetServer streamServer meetBot ];
        services.keymasq.enable = true;
        services.keymasq.installPackage = true;

        # Kept warm: the weights are 2.4GB and a CUDA context takes about a
        # second to stand up, neither of which anyone should pay per utterance.
        # It holds that context open, which keeps the T500 awake. Localhost only.
        systemd.user.services.asr-stream-server = pkgs.lib.mkIf gpuDictation {
          description = "Warm sherpa-onnx streaming server for push-to-talk dictation";
          wantedBy = [ "default.target" ];
          serviceConfig = {
            ExecStart = "${streamServer}/bin/asr-stream-server";
            Restart = "always";
            RestartSec = 2;
          };
        };

        # A keymasq keyboard action emits only one keycode, so every chord on the pad
        # has to be a macro. Macros live in /var/lib/keymasq as opaque blobs, so
        # recreate them here to keep the bindings reproducible. User service because
        # the macro store is reached over the per-user socket; retries because a user
        # unit cannot order itself against the system-level keymasqd.
        systemd.user.services.keymasq-macros = {
          description = "Recreate declarative keymasq macros";
          after = [ "keymasq-session.service" ];
          # nixos-rebuild does not start user units, so also hang this off the
          # session service: restarting that after a mapping change recreates the
          # macros too, rather than leaving them a login behind.
          wantedBy = [ "default.target" "keymasq-session.service" ];
          path = [ pkgs.coreutils ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = let
            keymasqBin = "${keymasq.packages.x86_64-linux.default}/bin/keymasq";
            # ctrl down, key down, key up, ctrl up. device_type must be "keyboard"
            # or playback routes to the wrong uinput device.
            withCtrl = code: builtins.toJSON {
              events = [
                { t_us = 0;     type = 1; code = 29;   value = 1; device_type = "keyboard"; }
                { t_us = 8000;  type = 1; code = code; value = 1; device_type = "keyboard"; }
                { t_us = 24000; type = 1; code = code; value = 0; device_type = "keyboard"; }
                { t_us = 32000; type = 1; code = 29;   value = 0; device_type = "keyboard"; }
              ];
            };
            macros = { ctrl_d = withCtrl 32; ctrl_u = withCtrl 22; };
            # --force overwrites an existing macro but errors with "not found" on
            # a new one, so neither flag alone is idempotent - fall back to it.
            create = name: json: let
              run = flags:
                "${keymasqBin} macros create ${flags}${name} ${pkgs.lib.escapeShellArg json}";
            in "( ${run ""} || ${run "-f "} )";
          in ''
            for _ in $(seq 30); do
              if ${pkgs.lib.concatStringsSep " && " (pkgs.lib.mapAttrsToList create macros)}; then
                exit 0
              fi
              sleep 2
            done
            echo "keymasqd never became available" >&2
            exit 1
          '';
        };
      };
    in
    rec {

      nixosConfigurations.vps1 =
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [
            (import ./machines/vps1/hardware-configuration.nix)
            (import ./machines/vps1/networking.nix)

            ({ config, lib, pkgs, ... }: import ./wireguard-to-vps.nix {
              privateKeyFile = config.age.secrets.wg-key.path;
              wgNetwork = import ./wg-network.nix;
              hostName = config.networking.hostName;
              inherit lib;
            })

            (harvest-admin-app.nixosModules.shop-app-services {
              appPort = 3006;
              registerPort = 8001;
              registerDb = "postgres";
              registerUser = "root";
            })
            ({config, ...}: {
              systemd.services.shop-app.serviceConfig.EnvironmentFile =
                config.age.secrets.shop-app-env.path;
            })

            autofarm2.nixosModules.default
            {
              services.autofarm = {
                enable = true;
                farmOperator.environment.TZ = "Australia/Melbourne";
                ecowitt.enable = true;
                veDirect = { enable = true; port = 8088; };
              };
              networking.firewall.interfaces.wg0 = {
                allowedUDPPorts = [ 1700 ]; # Semtech UDP from the gateway
                allowedTCPPorts = [ 8088 ]; # Ecowitt upload
              };
            }

            ({config, ...}: {
              services.nginx.enable = true;
              services.nginx.appendHttpConfig = ''
                map $request_method $eftpos_bridge_auth {
                  POST    off;
                  default "Restricted";
                }
              '';
              services.nginx.virtualHosts = {
                "castlemaineharvest.com.au" = {
                  root = harvest-front-page;
                  enableACME = true;
                  acmeRoot = null;
                  forceSSL = true;
                  serverAliases = ["www.castlemaineharvest.com.au"];
                };
                "admin.castlemaineharvest.com.au" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://127.0.0.1:3006";
                    extraConfig = ''
                      proxy_buffering off; # For SSE
                      error_page 502 503 504 @maintenance;
                    '';
                  };
                  locations."@maintenance" = {
                    extraConfig = ''
                      root /var/lib/shop-app-deploy;
                      default_type application/json;
                      add_header Cache-Control "no-store" always;
                      try_files /deploying.json =502;
                    '';
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://127.0.0.1:3006";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://127.0.0.1:3006";
                    extraConfig = "auth_basic off;";
                  };
                  locations."/api/handset/" = {
                    proxyPass = "http://127.0.0.1:3006";
                    extraConfig = ''
                      auth_basic off;
                      # MMS parts arrive as a raw body on POST /api/handset/media/<sha>;
                      # nginx's default 1m would 413 the bigger photos.
                      client_max_body_size 20m;
                      proxy_buffering off; # For SSE
                    '';
                  };
                  locations."= /api/eftpos/bridge-status" = {
                    proxyPass = "http://127.0.0.1:3006";
                    extraConfig = ''
                      # The registers' eftpos-bridge daemons POST here with their own token, which
                      # the app checks (EFTPOS_BRIDGE_TOKEN); they do not carry the humans' basic
                      # auth. The page's GET of the same URL stays behind it.
                      auth_basic $eftpos_bridge_auth;
                      error_page 502 503 504 @maintenance;
                    '';
                  };
                  serverAliases = ["www.admin.castlemaineharvest.com.au"];
                  basicAuthFile = config.age.secrets.shop-app-basic-auth.path;
                };
                "admin-dfs.castlemaineharvest.com.au" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8767";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8767";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8767";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.admin-dfs.castlemaineharvest.com.au"];
                  basicAuthFile = config.age.secrets.shop-app-basic-auth.path;
                };
                "meetthecandidatesmtalexander.com.au" = {
                  root = "${meetthecandidatesmtalexander}/site";
                  enableACME = true;
                  forceSSL = true;
                  serverAliases = ["www.meetthecandidatesmtalexander.com.au"];
                };
                "farmapp.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:9044";
                  };
                  serverAliases = ["www.farmapp.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farm-basic-auth.path;
                };
                "farmapp-dfs.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8769";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8769";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8769";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.farmapp-dfs.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farm-basic-auth.path;
                };
                "admin.terratactile.farm" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://127.0.0.1:5000";
                    proxyWebsockets = true;
                    extraConfig = ''
                      proxy_set_header Sec-WebSocket-Extensions "";
                    '';
                  };
                  serverAliases = ["www.admin.terratactile.farm"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
                "admin-dev.terratactile.farm" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:5000";
                    proxyWebsockets = true;
                    extraConfig = ''
                      proxy_set_header Sec-WebSocket-Extensions "";
                    '';
                  };
                  serverAliases = ["www.admin-dev.terratactile.farm"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
                "chirpstack.terratactile.farm" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://127.0.0.1:8080";
                    proxyWebsockets = true;
                  };
                  locations."~ ^/api\\." = {
                    extraConfig = ''
                      grpc_pass grpc://127.0.0.1:8080;

                      grpc_set_header Host $host;
                      grpc_set_header X-Real-IP $remote_addr;
                      grpc_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                      grpc_set_header X-Forwarded-Proto $scheme;
                    '';
                  };
                  serverAliases = ["www.chirpstack.terratactile.farm"];
                };
                "dfs.terratactile.farm" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8765";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8765";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8765";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.dfs.terratactile.farm"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
                "dfs-dfs.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8766";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8766";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8766";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.dfs-dfs.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
                "house.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8900";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8900";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8900";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.house.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.house-basic-auth.path;
                };
                "maths.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:9045";
                  };
                  serverAliases = ["www.maths.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farm-basic-auth.path;
                };
                "rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  serverAliases = ["www.rowanskewes.com"];
                  locations."= /touch-synth".return = "301 /touch-synth/";
                  locations."/touch-synth/" = {
                    alias = "${touch-synth}/";
                    index = "index.html";
                  };
                };
                "dfs-gardenos.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:8770";
                  };
                  locations."= /manifest.json" = {
                    proxyPass = "http://10.100.0.4:8770";
                    extraConfig = "auth_basic off;";
                  };
                  locations."^~ /icons/" = {
                    proxyPass = "http://10.100.0.4:8770";
                    extraConfig = "auth_basic off;";
                  };
                  serverAliases = ["www.dfs-gardenos.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
                "gardenos.rowanskewes.com" = {
                  enableACME = true;
                  forceSSL = true;
                  locations."/" = {
                    proxyPass = "http://10.100.0.4:4000";
                    extraConfig = ''proxy_set_header Authorization "";'';
                  };
                  serverAliases = ["www.gardenos.rowanskewes.com"];
                  basicAuthFile = config.age.secrets.farmtime-basic-auth.path;
                };
              };
              services.nginx.recommendedProxySettings = true;
              security.acme.defaults.email = "rowan.skewes@gmail.com";
              security.acme.acceptTerms = true;
              networking.firewall.allowedTCPPorts = [ 80 443 ];
            })

            ({pkgs, config, ...}: {
              security.acme = {
                acceptTerms = true;
                certs."castlemaineharvest.com.au" = {
                  email = "certs+rowan.skewes@gmail.com";
                  group = "nginx";
                  postRun = ''
                    cp ${config.security.acme.certs."castlemaineharvest.com.au".directory}/fullchain.pem /postgres-fullchain.pem
                    # The cert must be owned by postgres user
                    chown postgres:postgres /postgres-fullchain.pem
                    # Need to set to 600 otherwise get SSL error code 2147483661
                    chmod 600 /postgres-fullchain.pem
                    cp ${config.security.acme.certs."castlemaineharvest.com.au".directory}/key.pem /postgres-key.pem
                    chown postgres:postgres /postgres-key.pem
                    chmod 600 /postgres-key.pem
                  '';
                  dnsProvider = "namecheap";
                  credentialFiles = {
                    NAMECHEAP_API_USER_FILE = config.age.secrets.namecheap-api-user.path;
                    NAMECHEAP_API_KEY_FILE = config.age.secrets.namecheap-api-key.path;
                  };
                };
              };
              services.postgresql = {
                enable = true;
                package = pkgs.postgresql_17;
                extensions = [ pkgs.postgresql17Packages.postgis ];
                initdbArgs = ["--pwfile=${config.age.secrets.farmdb-pgpassword.path}"];
                initialScript = pkgs.writeText "initialScript" ''
                  CREATE EXTENSION postgis;
                  CREATE EXTENSION postgis_raster;
                '';
                settings = {
                  port = 5432;
                  ssl = "on";
                  ssl_cert_file = "/postgres-fullchain.pem";
                  ssl_key_file = "/postgres-key.pem";
                  archive_mode = "on";
                  archive_command = "env $(cat ${config.age.secrets.pgbackrest-credentials-env.path}) ${pkgs.pgbackrest}/bin/pgbackrest --stanza=farmdb archive-push %p";
                  archive_timeout = 300;
                };
                enableTCPIP = true; # Listen on 0.0.0.0
                authentication = ''
                  # Force SSL by only having 'hostssl' and no 'host' lines
                  hostssl all all 0.0.0.0/0 md5
                  hostssl all all ::0/0     md5
                '';
              };
              networking.firewall.allowedTCPPorts = [ 5432 ];
              # TODO make pgbackrest service module
              # TODO put postgres + pgbackrest configuration in autofarm with a few parameters
              # Creating backup repository
              # - cd ~/machine-configuration/secrets
              # - env $(agenix -i ~/.ssh/id_to_deploy_to_servers1 -d b2-credentials.age) \
              #       aws --endpoint-url https://s3.us-west-000.backblazeb2.com s3api create-bucket --bucket farmdb-backup
              # - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --stanza=farmdb --log-level-console=info stanza-create
              # - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --stanza=farmdb --log-level-console=info check
              # - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --stanza=farmdb --log-level-console=info info
              # Take first backup:
              # - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --stanza=farmdb --log-level-console=info --type=full backup
              # Restoring backups:
              # - restore from last backup:
              #   - stop the database
              #   - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --cmd="env $(cat /run/agenix/pgbackrest-credentials-env | tr '\n' ' ') $(readlink $(which pgbackrest))" --stanza=farmdb --log-level-console=detail --delta restore
              #   - start the database
              # - restore from point-in-time:
              #   - sudo -u postgres env $(cat /run/agenix/pgbackrest-credentials-env) $(readlink $(which pgbackrest)) --cmd="env $(cat /run/agenix/pgbackrest-credentials-env | tr '\n' ' ') $(readlink $(which pgbackrest))" --stanza=farmdb --log-level-console=detail --delta --type=time '--target=xxxx-xx-xx xx:xx:xx' restore
              #   - start the database
              #   - run 'SELECT pg_wal_replay_resume();'
              # Restore dev db from backup:
              #   - cd /home/rowan/machine-configuration/secrets
              #   - cat <<EOF > pgbackrest.conf
              #     [farmdb]
              #     pg1-path=/home/rowan/farm/autofarm/db/.db-data
              #     pg1-user=postgres
              #     repo1-retention-full=2
              #     repo1-type=s3
              #     repo1-path=/postgres
              #     repo1-s3-bucket=farmdb-backup
              #     repo1-s3-endpoint=s3.us-west-000.backblazeb2.com
              #     repo1-s3-region=us-west-000
              #     repo1-cipher-type=aes-256-cbc
              #     delta=y
              #     compress-type=zst
              #     compress-level=6
              #     EOF
              #   - env $(agenix -i ~/.ssh/id_rowan2 -d pgbackrest-credentials-env.age) \
              #       pgbackrest \
              #         --config=$PWD/pgbackrest.conf \
              #         --stanza=farmdb \
              #         --delta \
              #         restore
              #   - rm pgbackrest.conf
              environment.etc."pgbackrest/pgbackrest.conf".text = ''
                [farmdb]
                pg1-path=${config.services.postgresql.dataDir}
                pg1-user=postgres
                repo1-retention-full=2
                repo1-type=s3
                repo1-path=/postgres
                repo1-s3-bucket=farmdb-backup
                repo1-s3-endpoint=s3.us-west-000.backblazeb2.com
                repo1-s3-region=us-west-000
                repo1-cipher-type=aes-256-cbc
                # Force a checkpoint to start backup immediately.
                start-fast=y
                # Use delta restore.
                delta=y
                compress-type=zst
                compress-level=6
              '';
              systemd.services.postgres-backup-full = {
                path = [ pkgs.pgbackrest agenix.packages.x86_64-linux.agenix ];
                script = ''
                  confpath=${config.services.postgresql.dataDir}/postgresql.conf
                  if readlink "$confpath"; then
                    echo Copying postgresql.conf out of nix store so that it can have writable mode, required for restore
                    cp --remove-destination "$(readlink "$confpath")" "$confpath"
                    chmod +w "$confpath"
                  fi
                  env $(cat ${config.age.secrets.pgbackrest-credentials-env.path}) pgbackrest --stanza=farmdb --type=full backup
                '';
                serviceConfig.User = "postgres";
              };
              systemd.timers.postgres-backup-full = {
                partOf      = [ "postgres-backup-full.service" ];
                wantedBy    = [ "timers.target" ];
                timerConfig.OnCalendar = "*-1,7-1 3:33 Australia/Melbourne";
              };
              systemd.services.postgres-backup-incr = {
                path = [ pkgs.pgbackrest agenix.packages.x86_64-linux.agenix ];
                script = ''
                  confpath=${config.services.postgresql.dataDir}/postgresql.conf
                  if readlink "$confpath"; then
                    echo Copying postgresql.conf out of nix store so that it can have writable mode, required for restore
                    cp --remove-destination "$(readlink "$confpath")" "$confpath"
                    chmod +w "$confpath"
                  fi
                  env $(cat ${config.age.secrets.pgbackrest-credentials-env.path}) pgbackrest --stanza=farmdb --type=incr backup
                '';
                serviceConfig.User = "postgres";
              };
              systemd.timers.postgres-backup-incr = {
                partOf      = [ "postgres-backup-incr.service" ];
                wantedBy    = [ "timers.target" ];
                timerConfig.OnCalendar = "Wed 2:33 Australia/Melbourne";
              };
            })

            agenix.nixosModules.age
            ({...}: {
              age.secrets.shop-app-env.file = ./secrets/shop-app-env.age;
              age.secrets.wg-key.file = ./secrets/vps1-wg-key.age;
              age.secrets.shop-app-basic-auth.file = ./secrets/shop-app-basic-auth.age;
              age.secrets.shop-app-basic-auth.mode = "770";
              age.secrets.shop-app-basic-auth.owner = "nginx";
              age.secrets.shop-app-basic-auth.group = "nginx";
              age.secrets.farm-basic-auth.file = ./secrets/farm-basic-auth.age;
              age.secrets.farm-basic-auth.mode = "770";
              age.secrets.farm-basic-auth.owner = "nginx";
              age.secrets.farm-basic-auth.group = "nginx";
              age.secrets.farmtime-basic-auth.file = ./secrets/farmtime-basic-auth.age;
              age.secrets.farmtime-basic-auth.mode = "770";
              age.secrets.farmtime-basic-auth.owner = "nginx";
              age.secrets.farmtime-basic-auth.group = "nginx";

              age.secrets.house-basic-auth.file = ./secrets/house-basic-auth.age;
              age.secrets.house-basic-auth.mode = "770";
              age.secrets.house-basic-auth.owner = "nginx";
              age.secrets.house-basic-auth.group = "nginx";
              age.secrets.farmdb-pgpassword.file = ./secrets/farmdb-pgpassword.age;
              age.secrets.farmdb-pgpassword.mode = "770";
              age.secrets.farmdb-pgpassword.owner = "postgres";
              age.secrets.farmdb-pgpassword.group = "postgres";
              age.secrets."pgbackrest-credentials-env".file = ./secrets/pgbackrest-credentials-env.age;
              age.secrets."pgbackrest-credentials-env".mode = "440";
              age.secrets."pgbackrest-credentials-env".owner = "postgres";
              age.secrets."pgbackrest-credentials-env".group = "postgres";
              age.secrets.b2-credentials.file = ./secrets/b2-credentials.age;
              age.secrets.namecheap-api-user.file = ./secrets/namecheap-api-user.age;
              age.secrets.namecheap-api-key.file = ./secrets/namecheap-api-key.age;
              age.identityPaths = [ "/home/rowan/.ssh/id_to_deploy_to_servers1" ];
            })

            terminalEnv

            ({pkgs, ...}: {
              networking.hostName = "rowan-vps1";
              terminalEnv.promptName = "vps1";

              # Default hardware-configuration has no swap device,
              # causing nixos-rebuilt to crash
              swapDevices = pkgs.lib.mkOverride 5 [
                {
                  device = "/swapfile";
                  size = 3000; # MB
                }
              ];

              users.users.root.openssh.authorizedKeys.keys = [ vpsManagementPubkey ];

              services.openssh = {
                enable = true;
                settings = {
                  PasswordAuthentication = false;
                  PermitRootLogin = "no";
                  X11Forwarding = false;
                  # Don't allow inbound ssh connections to forward ports on 0.0.0.0
                  GatewayPorts = "no";
                };
                # Drop inactive sessions after 1.5 minutes.
                # This prevents stale sessions from stopping clients
                # reconnecting with port forwarding.
                extraConfig = ''
                  ClientAliveInterval 30
                  ClientAliveCountMax 3
                '';
              };

              services.journald.settings.Journal = { SystemMaxUse = "1G"; };

              users.users.rowan = {
                isNormalUser = true;
                extraGroups = [ "wheel" "docker" "dialout" "postgres" ];
                shell = pkgs.fish;
                openssh.authorizedKeys.keys = [
                  vpsManagementPubkey
                  pubkeyToDeployToVps # Allow other servers to SSH to this server
                ];
              };
              nix.settings.trusted-users = [ "rowan" ];
              security.sudo.wheelNeedsPassword = false;
              programs.fish.enable = true;

              nix.package = pkgs.nixVersions.latest;
              nix.extraOptions = "experimental-features = nix-command flakes";
              system.stateVersion = "22.05";
            })
          ];
        };

      nixosConfigurations.shop-server =
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [

            harvest-admin-app.nixosModules.admin-app-services

            ({ config, lib, pkgs, ... }: import ./wireguard-to-vps.nix {
              privateKeyFile = config.age.secrets.wg-key.path;
              wgNetwork = import ./wg-network.nix;
              hostName = config.networking.hostName;
              inherit lib;
            })

            agenix.nixosModules.age
            ({...}: {
              age.secrets.wg-key.file = ./secrets/shop-server-wg-key.age;
              age.identityPaths = [ "/home/rowan/.ssh/id_to_deploy_to_servers1" ];
            })

            terminalEnv

            ({config, pkgs, ...}: {
              imports =
                [./machines/shop-server-z230-hardware-configuration.nix
                ];

              networking.hostName = "shop-server";
              terminalEnv.promptName = "shop";

              networking.networkmanager.enable = true;

              # This machine is behind a router NAT
              networking.firewall.allowedTCPPorts = [
                8080 # Hasura
              ];

              virtualisation.docker.enable = true;

              environment.systemPackages = with pkgs; [
                pgcli
                postgresql
              ];

              # Use the systemd-boot EFI boot loader.
              boot.loader.systemd-boot.enable = true;
              boot.loader.efi.canTouchEfiVariables = true;

              # Enable firmware for rtl wireless chip
              nixpkgs.config.allowUnfree = true;
              hardware.enableAllFirmware = true;

              # The global useDHCP flag is deprecated, therefore explicitly set to false here.
              # Per-interface useDHCP will be mandatory in the future, so this generated config
              # replicates the default behaviour.
              networking.useDHCP = false;
              networking.interfaces.eno1.useDHCP = true;
              networking.interfaces.wlp0s20u4.useDHCP = true;

              # Select internationalisation properties.
              i18n.defaultLocale = "en_AU.UTF-8";

              # Set your time zone.
              time.timeZone = "Australia/Melbourne";

              services.openssh = {
                enable = true;
                settings = {
                  X11Forwarding = true; # To use the graphical Tyro terminal adapter Configuration.exe
                  PasswordAuthentication = false;
                  PermitRootLogin = "no";
                };
              };

              users.users.rowan = {
                isNormalUser = true;
                extraGroups = [
                  "wheel"  # Enable ‘sudo’ for the user.
                  "docker"
                ];
                openssh.authorizedKeys.keys = [ vpsManagementPubkey ];
                shell = pkgs.fish;
              };
              programs.fish.enable = true;

              nix.extraOptions = "experimental-features = nix-command flakes";
              system.stateVersion = "20.03"; # Did you read the comment?
            })
          ];
        };

      packages.x86_64-linux.shedPowerMonitor = shedPowerMonitor.package;
      devShells.x86_64-linux.shedPowerMonitor = pkgs.mkShell {
        buildInputs = [ pkgs.nodejs pkgs.nodePackages.node2nix ];
        NODE_PATH = shedPowerMonitor.NODE_PATH;
        shellHook = ''
          cd applications/shed-power-monitor;
          cat <<EOF
          Run:
              cat index.js | sed 's/DEVICE_PLACEHOLDER/\/dev\/vedirect-usb/' | node
          EOF
        '';
      };

      # Steps to reproduce laptop state:
      # - setup encrypted hard drive
      #   - boot nixos live usb
      #   - parted /dev/nvme0n1 -- mklabel gpt
      #   - parted /dev/nvme0n1 -- mkpart primary fat32 0% 512MiB
      #   - parted /dev/nvme0n1 -- mkpart primary 512MiB 100%
      #   - parted /dev/nvme0n1 -- set 1 esp on
      #   - parted /dev/nvme0n1 -- name 1 boot
      #   - parted /dev/nvme0n1 -- set 2 lvm on
      #   - parted /dev/nvme0n1 -- name 2 root
      #   - fdisk /dev/vda -l # show partition table
      #   - cryptsetup luksFormat /dev/disk/by-partlabel/root # here you create passphrase
      #   - cryptsetup luksOpen /dev/disk/by-partlabel/root root
      #   - lvmdiskscan # show volumes and partitions
      #   - pvcreate /dev/mapper/root
      #   - vgcreate vg /dev/mapper/root
      #   - lvcreate -L 8G -n swap vg
      #   - lvcreate -l '100%FREE' -n root vg
      #   - lvdisplay # show volumes and partitions created
      #   - mkfs.fat -F 32 -n boot /dev/disk/by-partlabel/boot
      #   - mkfs.ext4 -L root /dev/vg/root
      #   - mkswap -L swap /dev/vg/swap
      #   - mount /dev/disk/by-label/root /mnt
      #   - mkdir -p /mnt/boot
      #   - mount /dev/disk/by-label/boot /mnt/boot
      #   - swapon /dev/vg/swap
      #   - swapon -s
      # - install laptop config
      #   - copy /mnt/home/rowan/.ssh from backup
      #   - nix-shell -p git nixVersions.stable;
      #   - git clone git@github.com:rskew/machine-configuration /mnt/home/users/rowan/machine-configuration
      #   - nixos-install --root /mnt --flake /mnt/home/rowan/machine-configuration#rowan-p14
      # - reboot.
      #   - log in to root, set user password, log out, log in as user
      #   - subsequent rebuilds via:
      #     nixos-rebuild --use-remote-sudo switch --flake /root/machine-configuration#rowan-p14
      # - enable command-not-found on terminal
      #   - sudo nix-channel --add https://nixos.org/channels/nixos-unstable nixos
      #   - sudo nix-channel --update
      # - setup firefox
      #   - log in to firefox to get passwords and extensions, and load tabs from simple tab group backups
      #   - in about:config set ui.key.menuAccessKeyFocuses to false to disable showing menu when pressing alt (xmonad mod key)
      #   - in about:config set devPixelsPerPx to 2 to embiggen UI for hi-res screen
      # - to enable backups, add password files to /home/rowan/secrets/
      #   - restic-password for this machine's restic backup repository
      #   - restic-b2-appkey.env with B2_ACCOUNT_ID and B2_ACCOUNT_KEY
      # - create symlinks to dotfiles
      nixosConfigurations.rowan-p14 =
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [

            # SSH from corp laptop for reverse tunnel, don't commit this
            ({...}: {
              services.openssh = {
                enable = true;
                settings = {
                  PasswordAuthentication = true;
                  AllowUsers = [ "rowan@192.168.0.55" ];
                };
              };
            })

            terminalEnv
            windowManager
            graphicalPkgs
            #audioSystemConfig
            #musicPkgs
            (secondTailnetViaContainer { networkInterface = "wlp0s20f3"; })

            ({pkgs,...}: {
              environment.systemPackages = [ pkgs.android-tools pkgs.heimdall ];
              users.users.rowan.extraGroups = [ "adbusers" ];
              services.udev.extraRules = ''
                SUBSYSTEM=="usb", ATTR{idVendor}=="04e8", MODE="0666", GROUP="adbusers"
                SUBSYSTEM=="usb", ATTR{idVendor}=="04e8", ATTR{idProduct}=="685d", MODE="0666", GROUP="adbusers"
                SUBSYSTEM=="usb", ATTR{idVendor}=="04e8", ATTR{idProduct}=="6860", MODE="0666", GROUP="adbusers"
              '';
            })

            agenix.nixosModules.age
            ({...}: {
              age.secrets."b2-credentials".file = ./secrets/b2-credentials.age;
              age.secrets."restic-password".file = ./secrets/restic-password.age;
              age.identityPaths = [ "/home/rowan/.ssh/id_rowan2" ];
            })

            kmonad.nixosModules.default
            ({lib, ...}: {
              services.kmonad = {
                enable = true;
                package = kmonad.packages.x86_64-linux.default;
                keyboards = {
                  builtinKeyboard = {
                    device = "/dev/input/by-path/platform-i8042-serio-0-event-kbd";
                    config = builtins.readFile ./dotfiles/.config/kmonad/base.kbd;
                    defcfg = {
                      enable = true;
                      fallthrough = true;
                      allowCommands = true; # base.kbd's @ptt
                    };
                  };
                  texUsb = {
                    device = "/dev/input/by-id/usb-04d9_USB-HID_Keyboard_000000000407-event-kbd";
                    config = builtins.readFile ./dotfiles/.config/kmonad/base.kbd;
                    defcfg = {
                      enable = true;
                      fallthrough = true;
                      allowCommands = true; # base.kbd's @ptt
                    };
                  };
                };
              };
            })

            # Right Alt push-to-talk: kmonad (user kmonad) can write this FIFO but
            # not reach the session, so a user service relays it to push-to-talk.
            # stop is backgrounded so it cannot hold up the next start.
            ({ lib, pkgs, ... }: lib.mkIf gpuDictation {
              systemd.tmpfiles.rules = [
                "d /run/push-to-talk 0750 rowan kmonad -"
                "p /run/push-to-talk/ctl 0620 rowan kmonad -"
              ];
              systemd.user.services.push-to-talk-keyboard = {
                description = "Relay kmonad's Right Alt to push-to-talk";
                wantedBy = [ "default.target" ];
                serviceConfig = {
                  Restart = "always";
                  RestartSec = 2;
                };
                # Opened read-write so the read never sees EOF between writers.
                script = ''
                  exec 3<> /run/push-to-talk/ctl
                  while read -r cmd <&3; do
                    case "$cmd" in
                      start) /run/current-system/sw/bin/push-to-talk start ;;
                      stop) /run/current-system/sw/bin/push-to-talk stop & ;;
                    esac
                  done
                '';
              };
            })

            # Bind texUsb kmonad to the keyboard's udev device unit: replug
            # starts it (SYSTEMD_WANTS), unplug cleanly stops it (BindsTo).
            ({ lib, ... }: let
              dev = "dev-input-by\\x2did-usb\\x2d04d9_USB\\x2dHID_Keyboard_000000000407\\x2devent\\x2dkbd.device";
            in {
              services.udev.extraRules = ''
                ACTION=="add", SUBSYSTEM=="input", KERNEL=="event*", ENV{ID_SERIAL}=="04d9_USB-HID_Keyboard_000000000407", ENV{ID_USB_INTERFACE_NUM}=="00", TAG+="systemd", ENV{SYSTEMD_WANTS}+="kmonad-texUsb.service"
              '';
              systemd.paths.kmonad-texUsb.wantedBy = lib.mkForce [ ]; # drop the poller
              systemd.services.kmonad-texUsb = {
                bindsTo = [ dev ];
                after = [ dev ];
                startLimitIntervalSec = 0; # a plug-time hiccup can't lock it out
                serviceConfig.Restart = lib.mkForce "on-failure";
              };
            })

            # usb oscilloscope
            ({ pkgs, ...}: {
              services.udev.packages = [ pkgs.openhantek6022 ];
              environment.systemPackages = [ pkgs.openhantek6022 ];
            })

            gamepadControl

            # Keep the Realtek SD card reader out of runtime suspend; it misses
            # card-detect interrupts while suspended so inserted cards are never seen.
            ({...}: {
              services.udev.extraRules = ''
                ACTION=="add", SUBSYSTEM=="pci", DRIVER=="rtsx_pci", ATTR{power/control}="on"
              '';
            })

            ({config, pkgs, ...}: {
              imports =
                [ # Include the results of the hardware scan.
                  ./machines/p14-hardware-configuration.nix
                ];

              services.displayManager.gdm.enable = true;

              boot.initrd.luks.devices = {
                root = {
                  device = "/dev/nvme0n1p2";
                };
              };
              # Use the systemd-boot EFI boot loader.
              boot.loader.efi.canTouchEfiVariables = true;
              boot.loader.grub = {
                enable = true;
                efiSupport = true;
                enableCryptodisk = true;
                device = "nodev";
              };

              networking.hostName = "rowan-p14";
              terminalEnv.promptName = "p14";
              networking.networkmanager.enable = true;
              services.resolved.enable = true;
              networking.firewall.allowedTCPPorts = [
                3006 # shop app backend
                3007 # shop app backend
                8765
              ];
              networking.firewall.interfaces."br-agents".allowedTCPPorts = [ 9103 ];

              services.tailscale.enable = true;

              # mDNS
              services.avahi.enable = true;
              services.avahi.nssmdns4 = true;
              services.avahi.publish.addresses = true;
              services.avahi.publish.enable = true;

              time.timeZone = "Australia/Melbourne";

              # The global useDHCP flag is deprecated, therefore explicitly set to false here.
              # Per-interface useDHCP will be mandatory in the future, so this generated config
              # replicates the default behaviour.
              networking.useDHCP = false;
              networking.interfaces.enp0s31f6.useDHCP = true;
              networking.interfaces.wlp0s20f3.useDHCP = true;

              # Select internationalisation properties.
              i18n.defaultLocale = "en_AU.UTF-8";

              programs.gnupg.agent = {
                enable = true;
                enableSSHSupport = true;
              };
              # programs.niri enables gnome-keyring, which enables gcr-ssh-agent,
              # which grabs SSH_AUTH_SOCK and caches unlocked keys for the whole
              # session with no way to turn that off. Use gpg-agent for ssh instead.
              services.gnome.gcr-ssh-agent.enable = false;
              services.xserver.updateDbusEnvironment = true;

              virtualisation.docker.enable = true;
              virtualisation.libvirtd.enable = true;

              # VA-API for the Iris Xe; without it browsers decode/encode
              # video calls on the CPU.
              hardware.graphics.extraPackages = [ pkgs.intel-media-driver ];
              # Load HuC: iHD only exposes TGL's low-power (VDEnc) encoders,
              # including VP9 for Meet, when it's authenticated.
              boot.kernelParams = [ "i915.enable_guc=2" ];

              # The T500, off unless gpuDictation is on - see the top of this
              # file for why dictation is the only
              # job it has. `open` is the open kernel modules, not an open
              # driver: userspace and CUDA stay proprietary either way, so the
              # unfree predicate below is what actually keeps the machine clean
              # while this is off. It is scoped to the three driver packages;
              # the CUDA redistributables come from the separate asrPkgs set.
              #
              # PRIME offload, so the displays stay on the Iris Xe and the T500
              # only wakes for CUDA - though the warm dictation server holds a
              # context open, so in practice it stays awake while enabled.
              nixpkgs.config.allowUnfreePredicate = pkg:
                gpuDictation && builtins.elem (pkgs.lib.getName pkg) [
                  "nvidia-x11" "nvidia-settings" "nvidia-persistenced"
                ];
              services.xserver.videoDrivers = pkgs.lib.mkIf gpuDictation [ "nvidia" ];
              hardware.graphics.enable = pkgs.lib.mkIf gpuDictation true;
              hardware.nvidia = pkgs.lib.mkIf gpuDictation {
                open = true;
                modesetting.enable = true;
                # The warm dictation server's CUDA context lives across suspend; without
                # the nvidia-suspend/resume hooks its VRAM state is lost and the first
                # decode after resume takes an Xid 31 fault that needs a reboot.
                powerManagement.enable = true;
                prime = {
                  intelBusId = "PCI:0:2:0";
                  nvidiaBusId = "PCI:1:0:0";
                  offload.enable = true;
                  offload.enableOffloadCmd = true;
                };
              };
              # glvnd tries 10_nvidia before 50_mesa, so without this Firefox's
              # WebRender ran on the T500 and every frame crossed PCIe to niri
              # on the Iris Xe. CUDA doesn't go through EGL, so dictation is unaffected.
              environment.sessionVariables.__EGL_VENDOR_LIBRARY_FILENAMES =
                pkgs.lib.mkIf gpuDictation "/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json";
              # mutter 51.1 segfaults in add_drm_device on the T500's nvidia-drm
              # node (no CRTCs), so gdm's greeter never starts. The T500 drives
              # no displays, so make mutter skip it.
              services.udev.extraRules = pkgs.lib.mkIf gpuDictation ''
                SUBSYSTEM=="drm", KERNEL=="card*", SUBSYSTEMS=="pci", ATTRS{vendor}=="0x10de", TAG+="mutter-device-ignore"
              '';
              # The NixOS CUDA team's cache: has asrPkgs' cudnn and CUDA
              # onnxruntime, which cache.nixos.org never will (unfree).
              nix.settings.substituters = pkgs.lib.mkIf gpuDictation [ "https://cache.nixos-cuda.org" ];

              users.users.rowan = {
                isNormalUser = true;
                extraGroups = [ "wheel" "docker" "dialout" "audio" "realtime" "netdev" ];
                shell = pkgs.fish;
              };
              # This is required for lightdm to prefill username on login
              programs.fish.enable = true;
              # This is required to use completions that come from
              # installed packages
              programs.fish.vendor.completions.enable = true;

              services.redshift.enable = true;
              # Used by redshift
              location = {
                # Melbourne
                latitude = -37.8136;
                longitude = 144.9631;
              };

              # Disable fingerprint reader
              systemd.services.fprintd.enable = false;

              # Backups
              # Creating backup repository
              # - cd ~/machine-configuration/secrets
              # - env (agenix -i ~/.ssh/id_rowan2 -d b2-credentials.age) RESTIC_PASSWORD=(agenix -i ~/.ssh/id_rowan2 -d restic-password.age) fish
              # - aws --endpoint-url https://s3.us-west-000.backblazeb2.com s3api create-bucket --bucket restic-backups-rowan-p14
              # - restic init --repo s3:https://s3.us-west-000.backblazeb2.com/restic-backups-rowan-p14
              # Restoring backups:
              # - get snapshot ID to restore (if not using 'latest') via:
              #       aws --endpoint-url https://s3.us-west-000.backblazeb2.com s3 ls s3://restic-backups-rowan-p14/snapshots/ | sed 's/^[ ]*//' | cut -d' ' --complement -f1  | sort -r
              # - restic -r <repo> restore <snapshot> --target <dir>
              # e.g. restic -r s3:https://s3.us-west-000.backblazeb2.com/restic-backups-rowan-p14 restore latest --target ~/restored-backups/2022-04-10
              services.restic.backups = {
                remotebackup = {
                  dynamicFilesFrom = ''
                    echo '
                      /home/rowan/.ssh
                      /home/rowan/org
                      /home/rowan/library
                      /home/rowan/screenshots
                      /home/rowan/memes
                      /home/rowan/Pictures
                      /home/rowan/drawings
                      /home/rowan/farm
                      /home/rowan/harvest
                      /home/rowan/projects
                      /home/rowan/Downloads/STG-backups*
                    '
                  '';
                  repository = "s3:https://s3.us-west-000.backblazeb2.com/restic-backups-rowan-p14";
                  passwordFile = config.age.secrets.restic-password.path;
                  environmentFile = config.age.secrets.b2-credentials.path;
                  timerConfig = {
                    OnCalendar = "daily";
                  };
                  initialize = true;
                };
              };

              nix.extraOptions = ''
                experimental-features = nix-command flakes
              '';
              nix.settings.trusted-public-keys = [ "silverpond:DvvEdyKZvc86cR1o/a+iJxnb7JxMCBzvSTjjEQIY8+g=" ]
                ++ pkgs.lib.optional gpuDictation "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M=";
              nix.settings.trusted-users = [ "rowan" ];
              nix.settings.trusted-substituters = [ "ssh-ng://rowan@tsuruhashi" ];
              system.stateVersion = "21.11";
            })
          ];
      };

      # Steps to reproduce machine state:
      # - make sure bios is set to uefi boot
      # - boot from nixos live usb
      # - nix --extra-experimental-features nix-command --extra-experimental-features flakes run github:kirillrdy/nixos-installer/e887b94a444c7590e3dfb151565a8f1c8b184482 -- -device /dev/nvme0n1 -encrypt
      # - reboot
      # - install machine config
      #   - copy /home/rowan/.ssh from backup
      #   - git clone git@github.com:rskew/machine-configuration /home/users/rowan/machine-configuration
      #   - nixos-rebuild --user-remote-sudo switch --flake /home/rowan/machine-configuration#peanut-butter-toast
      # - reboot
      #   - log in to root, set user password, log out, log in as user
      # - "ssh-add -c" priv keys
      # - enable command-not-found on terminal
      #   - sudo nix-channel --add https://nixos.org/channels/nixos-unstable nixos
      #   - sudo nix-channel --update
      # - setup firefox
      #   - log in to firefox to get passwords and extensions
      #   - in about:config set ui.key.menuAccessKeyFocuses to false to disable showing menu when pressing alt (xmonad mod key)
      # - to enable backups, add password files to /home/rowan/secrets/
      #   - restic-password for this machine's restic backup repository
      #   - restic-b2-appkey.env with B2_ACCOUNT_ID and B2_ACCOUNT_KEY
      nixosConfigurations.peanut-butter-toast =
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {inherit pkgs;};
          modules = [

            terminalEnv
            windowManager
            graphicalPkgs

            ({ config, lib, pkgs, ... }: import ./wireguard-to-vps.nix {
              privateKeyFile = config.age.secrets.wg-key.path;
              wgNetwork = import ./wg-network.nix;
              hostName = config.networking.hostName;
              inherit lib;
            })

            agenix.nixosModules.age
            ({...}: {
              age.secrets.wg-key.file = ./secrets/peanut-butter-toast-wg-key.age;
              age.identityPaths = [ "/home/rowan/.ssh/id_to_deploy_to_servers1" ];
            })

            gardenos.nixosModules.default
            ({...}: {
              services.gardenos-hub = {
                enable = true;
                follow = "gardenos";
                home = "gardenos";                     # whose owner is the hub's first, by gardenos-hub-link
                host = "gardenos.rowanskewes.com";     # the public name: passkeys are made for it
                # Localhost, and the dev box's end of the tunnel to the VPS (docs/vps.md).
                listenAddresses = [ "127.0.0.1" "10.100.0.4" ];
                trustedProxies = [ "10.100.0.1" ];     # the VPS, for members' addresses in rate limits
              };
              # The owner's own network: the hub's port open on the tunnel alone.
              networking.firewall.interfaces.wg0.allowedTCPPorts = [ 4000 ];
            })

            kmonad.nixosModules.default
            ({lib, ...}: {
              services.kmonad = {
                enable = true;
                package = kmonad.packages.x86_64-linux.default;
                keyboards = {
                  texKeyboardUsb = {
                    device = "/dev/input/by-path/pci-0000:00:14.0-usbv2-0:5:1.0-event-kbd";
                    config = builtins.readFile ./dotfiles/.config/kmonad/base.kbd;
                    defcfg = {
                      enable = true;
                      fallthrough = true;
                      allowCommands = false;
                    };
                  };
                };
              };
            })

            # usb oscilloscope
            ({ pkgs, ...}: {
              services.udev.packages = [ pkgs.openhantek6022 ];
              environment.systemPackages = [ pkgs.openhantek6022 ];
            })

            ({config, pkgs, ...}: {
              imports = [ ./machines/peanut-butter-toast-hardware-configuration.nix ];
              security.tpm2.enable = false; # prevents "a start job is running for /dev/tpmrm0 ( _ / 1min 30s)"

              # Select internationalisation properties.
              i18n.defaultLocale = "en_AU.UTF-8";

              services.redshift.enable = true;
              # Used by redshift
              location = {
                # Melbourne
                latitude = -37.8136;
                longitude = 144.9631;
              };

              boot.loader.systemd-boot.enable = true;
              boot.loader.efi.canTouchEfiVariables = true;

              networking.hostId = "00000000";
              networking.hostName = "rowan-peanut-butter-toast";
              terminalEnv.promptName = "pbt";

              networking.networkmanager.enable = true;
              services.resolved.enable = true;

              # mDNS
              services.avahi.enable = true;
              services.avahi.nssmdns4 = true;
              services.avahi.publish.addresses = true;
              services.avahi.publish.enable = true;

              # The global useDHCP flag is deprecated, therefore explicitly set to false here.
              # Per-interface useDHCP will be mandatory in the future, so this generated config
              # replicates the default behaviour.
              networking.useDHCP = false;
              networking.interfaces.eno1.useDHCP = true;
              networking.interfaces.wls4.useDHCP = true;

              services.tailscale.enable = true;

              programs.gnupg.agent = {
                enable = true;
                enableSSHSupport = true;
              };
              # The gnome desktop enables gnome-keyring, which enables
              # gcr-ssh-agent, which grabs SSH_AUTH_SOCK and caches unlocked keys
              # for the whole session with no way to turn that off. Use gpg-agent
              # for ssh instead.
              services.gnome.gcr-ssh-agent.enable = false;

              services.openssh = {
                enable = true;
                settings = {
                  PasswordAuthentication = false;
                  PermitRootLogin = "no";
                  X11Forwarding = false;
                  # Don't allow inbound ssh connections to forward ports on 0.0.0.0
                  GatewayPorts = "no";
                };
                # Drop inactive sessions after 1.5 minutes.
                # This prevents stale sessions from stopping clients
                # reconnecting with port forwarding.
                extraConfig = ''
                  ClientAliveInterval 30
                  ClientAliveCountMax 3
                '';
              };

              time.timeZone = "Australia/Melbourne";

              virtualisation.docker.enable = true;

              services.displayManager.gdm.enable = true;

              programs.fish.enable = true;
              programs.fish.vendor.completions.enable = true;
              users.users.rowan = {
                isNormalUser = true;
                extraGroups = [ "wheel" "docker" "dialout" ];
                shell = pkgs.fish;
                openssh.authorizedKeys.keys = [ vpsManagementPubkey ];
              };

              nix.extraOptions = "experimental-features = nix-command flakes";
              nix.settings.trusted-public-keys = [ "silverpond:DvvEdyKZvc86cR1o/a+iJxnb7JxMCBzvSTjjEQIY8+g=" ];
              nix.settings.trusted-users = [ "rowan" ];
              system.stateVersion = "24.11";
            })
          ];
      };

      nixosConfigurations.farm-server-wyse =
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          modules = [

            autofarm2.nixosModules.ve-direct
            ({...}: {
              services.autofarm-ve-direct = {
                #enable = true;
                device = "/dev/serial/by-id/usb-VictronEnergy_BV_VE_Direct_cable_VE6INUFY-if00-port0";
              };
            })

            ({ config, lib, pkgs, ... }: import ./wireguard-to-vps.nix {
              privateKeyFile = config.age.secrets.wg-key.path;
              wgNetwork = import ./wg-network.nix;
              hostName = config.networking.hostName;
              inherit lib;
            })

            agenix.nixosModules.age
            ({...}: {
              age.secrets.wg-key.file = ./secrets/farm-server-wyse-wg-key.age;
              age.identityPaths = [ "/home/rowan/.ssh/id_to_deploy_to_servers1" ];
            })

            ({config, pkgs, ...}: {
              imports =
                [./machines/farm-server-wyse-hardware-configuration.nix
                ];
              networking.hostName = "farm-server-wyse";
              networking.useDHCP = false;
              networking.networkmanager.enable = true;
              networking.networkmanager.settings.connection.autoconnect-retries = 0;

              networking.firewall.allowedTCPPorts = [
                8006 # irrigation control backend
              ];

              # Select internationalisation properties.
              i18n.defaultLocale = "en_AU.UTF-8";
              # Set your time zone.
              time.timeZone = "Australia/Melbourne";

              services.openssh = {
                enable = true;
                settings = {
                  PasswordAuthentication = false;
                  PermitRootLogin = "no";
                  X11Forwarding = false;
                };
              };

              environment.systemPackages = with pkgs; [
                git vim-full fzf btop
                unixtools.netstat
              ];

              users.users.rowan = {
                isNormalUser = true;
                extraGroups = [
                  "wheel"  # Enable ‘sudo’ for the user.
                  "docker"
                  "usb" "dialout" "uucp"
                ];
                openssh.authorizedKeys.keys = [ vpsManagementPubkey ];
                shell = pkgs.fish;
              };
              programs.fish.enable = true;

              services.journald.settings.Journal = { SystemMaxUse = "200M"; };

              # Slim it down
              services.speechd.enable = false;
              hardware.graphics.enable = false;
              services.pipewire.enable = false;
              services.libinput.enable = false;

              nix.extraOptions = "experimental-features = nix-command flakes";
              nix.settings.trusted-users = [ "rowan" ];
              system.stateVersion = "25.05"; # Did you read the comment?
            })
          ];
        };
    };
}
