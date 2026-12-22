{
  rev,
  lib,
  stdenv,
  makeWrapper,
  makeFontsConf,
  fish,
  ddcutil,
  brightnessctl,
  networkmanager,
  lm_sensors,
  swappy,
  wl-clipboard,
  libqalculate,
  bash,
  hyprland,
  material-symbols,
  rubik,
  nerd-fonts,
  qt6,
  quickshell,
  aubio,
  libcava,
  fftw,
  pipewire,
  xkeyboard-config,
  cmake,
  ninja,
  pkg-config,
  caelestia-cli,
  caelestia-lib,
  m3shapes,
  debug ? false,
  withCli ? false,
  extraRuntimeDeps ? [],
}: let
  version = "1.0.0";

  qs =
    if quickshell ? withModules
    then quickshell.withModules [qt6.qtimageformats qt6.qtmultimedia caelestia-lib m3shapes]
    else quickshell;

  runtimeDeps =
    [
      fish
      ddcutil
      brightnessctl
      networkmanager
      lm_sensors
      swappy
      wl-clipboard
      libqalculate
      bash
      hyprland
    ]
    ++ extraRuntimeDeps
    ++ lib.optional withCli caelestia-cli;

  fontconfig = makeFontsConf {
    fontDirectories = [material-symbols rubik nerd-fonts.caskaydia-cove];
  };

  cmakeBuildType =
    if debug
    then "Debug"
    else "Release";

  plugin = stdenv.mkDerivation {
    inherit cmakeBuildType;
    name = "caelestia-qml-plugin${lib.optionalString debug "-debug"}";
    src = lib.fileset.toSource {
      root = ./..;
      fileset = lib.fileset.union ./../CMakeLists.txt ./../plugin;
    };

    nativeBuildInputs = [cmake ninja pkg-config];
    buildInputs = [caelestia-lib qt6.qtbase qt6.qtdeclarative qt6.qtmultimedia qt6.qtshadertools libqalculate pipewire aubio libcava fftw lm_sensors];

    dontWrapQtApps = true;
    cmakeFlags = [
      (lib.cmakeFeature "ENABLE_MODULES" "plugin")
      (lib.cmakeFeature "INSTALL_QMLDIR" qt6.qtbase.qtQmlPrefix)
      (lib.cmakeFeature "VERSION" version)
      (lib.cmakeFeature "GIT_REVISION" "cached")
      (lib.cmakeFeature "DISTRIBUTOR" "nix-flake")
    ];
  };
in
  stdenv.mkDerivation {
    inherit version cmakeBuildType;
    pname = "caelestia-shell${lib.optionalString debug "-debug"}";
    src = lib.fileset.toSource {
      root = ./..;
      fileset = lib.fileset.unions [
        ./../CMakeLists.txt
        ./../shell.qml
        ./../LICENSE
        ./../assets
        ./../components
        ./../daemons
        ./../modules
        ./../services
        ./../utils
      ];
    };

    nativeBuildInputs = [cmake ninja makeWrapper qt6.wrapQtAppsHook];
    buildInputs = [qs plugin xkeyboard-config qt6.qtbase qt6.qtimageformats qt6.qtmultimedia caelestia-lib m3shapes];
    propagatedBuildInputs = runtimeDeps;

    cmakeFlags = [
      (lib.cmakeFeature "ENABLE_MODULES" "shell")
      (lib.cmakeFeature "INSTALL_QSCONFDIR" "${placeholder "out"}/share/caelestia-shell")
    ];

    dontStrip = debug;

    prePatch = ''
      substituteInPlace assets/pam.d/fprint \
        --replace-fail pam_fprintd.so /run/current-system/sw/lib/security/pam_fprintd.so
      substituteInPlace assets/pam.d/howdy \
        --replace-fail pam_howdy.so /run/current-system/sw/lib/security/pam_howdy.so
      substituteInPlace assets/pam.d/visage \
        --replace-fail pam_visage.so /run/current-system/sw/lib/security/pam_visage.so
    '';

    postInstall = ''
      makeWrapper ${qs}/bin/qs $out/bin/caelestia-shell \
        --prefix PATH : "${lib.makeBinPath runtimeDeps}" \
        --set FONTCONFIG_FILE "${fontconfig}" \
        --set CAELESTIA_XKB_RULES_PATH ${xkeyboard-config}/share/xkeyboard-config-2/rules/base.lst \
        --add-flags "-p $out/share/caelestia-shell"

      mkdir -p $out/share/caelestia/components
      for ini in ${plugin}/share/caelestia/components/*.ini; do
        substitute "$ini" "$out/share/caelestia/components/$(basename "$ini")" \
          --replace-fail "GitRevision=cached" "GitRevision=${rev}"
      done
    '';

    passthru = {
      inherit plugin;
    };

    meta = {
      description = "A fluid, morphing shell for your Linux desktop";
      homepage = "https://github.com/caelestia-dots/shell";
      license = lib.licenses.gpl3Only;
      mainProgram = "caelestia-shell";
    };
  }
