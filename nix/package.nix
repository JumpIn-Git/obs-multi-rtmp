{
  lib,
  stdenv,
  cmake,
  ninja,
  pkg-config,
  obs-studio,
  kdePackages,
  ffmpeg,
  curl,
  zlib,
  openssl,
  simde,
  qrcodegencpp,
  libGL,
  mesa,
}:

let
  version =
    let
      spec = builtins.fromJSON (builtins.readFile ../buildspec.json);
    in
    lib.strings.trim spec.version;

  # nixpkgs' qrcodegencpp is a bare static archive + header submodule layout
  # (include/qrcodegen/qrcodegen.hpp, lib/libqrcodegencpp.a) with neither a
  # pkg-config file nor a CMake config. Upstream obs-multi-rtmp looks for a
  # CMake config first and otherwise REQUIREDs a qrcodegencpp.pc whose
  # includedir must reach the header itself (the source does
  # `#include <qrcodegen.hpp>`). Synthesize that .pc here.
  #
  # NOTE: CMake consumes the .pc via IMPORTED_TARGET, which normally adds
  # the includedir -- but nixpkgs' pkg-config wrapper strips system -I
  # flags, which drops it. NIX_CFLAGS_COMPILE below re-adds it directly.
  qrcodegencppPc = stdenv.mkDerivation {
    pname = "qrcodegencpp-pc";
    version = qrcodegencpp.version;
    nativeBuildInputs = [ pkg-config ];
    dontUnpack = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/lib/pkgconfig
      cat > $out/lib/pkgconfig/qrcodegencpp.pc <<EOF
      prefix=${qrcodegencpp}
      exec_prefix=''${prefix}
      libdir=''${prefix}/lib
      includedir=''${prefix}/include/qrcodegen

      Name: qrcodegencpp
      Description: QR Code generator library (C++)
      Version: ${qrcodegencpp.version}
      Libs: -L''${libdir} -lqrcodegencpp
      Cflags: -I''${includedir}
      EOF
      runHook postInstall
    '';
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "obs-multi-rtmp";
  inherit version;
  src = ../.;

  strictDeps = true;
  __structuredAttrs = true;

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
  ];

  buildInputs = [
    obs-studio
    kdePackages.qtbase
    ffmpeg.dev
    ffmpeg.lib
    curl
    zlib
    openssl
    simde
    qrcodegencpp
    # Qt 6.12's Qt6GuiConfig requires WrapOpenGL (OpenGL/EGL + Vulkan
    # headers) — without these in CMAKE_PREFIX_PATH the Qt6 component
    # lookup fails. These are build-time only; the plugin .so does not link
    # OpenGL itself.
    libGL
    mesa
    qrcodegencppPc
  ];

  cmakeFlags = [
    (lib.cmakeBool "ENABLE_QT" true)
    (lib.cmakeBool "ENABLE_FRONTEND_API" true)
    (lib.cmakeBool "ENABLE_CONNECTION_TESTS" false)
    (lib.cmakeBool "CMAKE_COMPILE_WARNING_AS_ERROR" false)
    # The project's CMakeLists.txt declares compatibility up to 3.30;
    # nixpkgs currently ships CMake 4.5. The build is unaffected (the range
    # only sets the policy floor), so keep the project's own cap.
    (lib.cmakeOptionType "string" "CMAKE_POLICY_VERSION_MINIMUM" "3.5")
    # Stdenv already contributes these prefixes, but OBS's libobsConfig
    # hard-codes its own store path for libobsTargets, and Qt6Gui needs
    # WrapOpenGL from libGL/mesa. Be explicit.
    (lib.cmakeOptionType "path" "CMAKE_PREFIX_PATH"
      (lib.concatStringsSep ":" [
        "${obs-studio}"
        "${kdePackages.qtbase.dev}"
        "${kdePackages.qtbase.out}"
        "${libGL.dev}"
        "${mesa}"
      ]))
    # Legacy plugin layout (see postInstall): lib/<libdir>/obs-plugins + share/obs/obs-plugins.
    (lib.cmakeOptionType "string" "CMAKE_INSTALL_LIBDIR" "lib")
    (lib.cmakeOptionType "string" "CMAKE_INSTALL_DATAROOTDIR" "share")
    (lib.cmakeOptionType "string" "CMAKE_BUILD_TYPE" "Release")
    # Upstream's presets force C++20, but the plain CMakeLists defaults to
    # C++17 (cmake/common/compiler_common.cmake). Match the presets.
    (lib.cmakeOptionType "string" "CMAKE_CXX_STANDARD" "20")
    (lib.cmakeBool "CMAKE_CXX_STANDARD_REQUIRED" true)
  ];

  # The upstream source includes <qrcodegen.hpp> (i.e. the header dir
  # itself must be on the include path); pkg-config IMPORTED_TARGET loses
  # it through nixpkgs' wrapper (see qrcodegencppPc above).
  NIX_CFLAGS_COMPILE = "-I${qrcodegencpp}/include/qrcodegen";

  # find_package(qrcodegencpp) falls back to pkg-config; make sure CMake can
  # see the synthesized .pc (the derivation above is also in buildInputs, and
  # stdenv would add it, but do not rely on that alone).
  preConfigure = ''
    export PKG_CONFIG_PATH="${qrcodegencppPc}/lib/pkgconfig''${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
    export CMAKE_PREFIX_PATH="${obs-studio}:${kdePackages.qtbase.dev}:${kdePackages.qtbase.out}:${libGL.dev}:${mesa}''${CMAKE_PREFIX_PATH:+:$CMAKE_PREFIX_PATH}"
  '';

  postInstall = ''
    mkdir -p $out/lib/obs-modules/plugins $out/share/obs/obs-modules/plugins
    ln -sf ../../obs-plugins/obs-multi-rtmp.so $out/lib/obs-modules/plugins/obs-multi-rtmp.so
    ln -sfn ../../../obs/obs-plugins/obs-multi-rtmp $out/share/obs/obs-modules/plugins/obs-multi-rtmp
  '';

  # The .so links Qt6/OBS/FFmpeg/curl through the OBS executable's own
  # library path at runtime; nothing to wrap here.
  dontWrapQtApps = true;

  passthru = {
    inherit qrcodegencppPc;
    obs-studio = obs-studio;
  };

  meta = {
    description = "Multi-site simultaneous broadcast plugin for OBS Studio (with TikTok support)";
    homepage = "https://github.com/Loukious/obs-multi-rtmp";
    license = lib.licenses.gpl2Only;
    maintainers = [ ];
    platforms = lib.platforms.linux;
  };
})
