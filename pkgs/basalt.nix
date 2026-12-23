# /pkgs/basalt.nix
#
# Basalt (jesdga95/basalt): a C++/CUDA inference engine for NVIDIA Blackwell
# (sm_120) that serves `.basalt` model packs behind an OpenAI- and
# Anthropic-compatible HTTP server. Built from source against nixpkgs' CUDA 13
# toolkit, like the engine it replaces.
#
# `basalt serve` does not run the model by itself: it runs the Python server in
# serve/ over the compiled engine, and both find their files from the *install
# root* — the directory above the binary. So this derivation installs the same
# tree a release archive unpacks to:
#
#   $out/bin/basalt{,-bench,-device,-vision}  the programs (serve, the page, the image sidecar)
#   $out/serve/                               the Python server, `python -m serve.server`
#   $out/data/                                the expert profiles and flag table read at start
#   $out/tools/, $out/docs/                   what the server and the tools import
#   $out/uv.lock, pyproject.toml              what serve/doctor.py compares the Python against
#   $out/.venv/bin/python                     -> the Nix Python below
#
# Two deliberate departures from an upstream build:
#
#   -DBASALT_PYTHON_ENV=OFF — the `python_env` target would `uv sync` at build
#   time, a network fetch in a build that has none. The environment is a Nix
#   `python3.withPackages` set instead (pyproject.toml's dependencies), linked
#   in as .venv/bin/python. Nixpkgs' Python is not a venv and carries PEP 668's
#   EXTERNALLY-MANAGED marker, which is exactly what serve/doctor.py looks for
#   to accept an interpreter whose packages the distro chose: it then checks the
#   packages are *present*, and not that each sits at the version uv.lock pins.
#
#   -DBASALT_MODELS — the default compiled set is derived from the shared
#   basalt-defaults.nix model table. Each alias names its architecture; the
#   qwen4exp engine covers both flashnext and qwen4. Override `models` only for
#   special builds, and change model metadata in basalt-defaults.nix.
{
  pkgs,
  lib,
  basaltSrc,
  basaltDefaults ? import ../basalt-defaults.nix,
  models ?
    lib.unique (
      lib.mapAttrsToList (_: model: model.architecture) basaltDefaults.models
    ),
}: let
  versionMatch =
    builtins.match
    ".*project\\(basalt VERSION ([0-9.]+) LANGUAGES.*"
    (builtins.readFile "${basaltSrc}/CMakeLists.txt");
  version =
    if versionMatch == null
    then throw "Could not determine the Basalt version from ${basaltSrc}/CMakeLists.txt"
    else builtins.head versionMatch;

  # pyproject.toml's dependencies, from Nix rather than from uv.
  pythonEnv =
    pkgs.python3.withPackages
    (ps:
      with ps; [
        numpy
        jinja2
        markupsafe
        regex
        pyyaml
        tqdm
        pillow
        pypdf
        psutil
      ]);

  # A semicolon list, as cmake/models.cmake reads it. Bash's IFS does not split
  # on ';', so this reaches cmake as one -D argument and cmake reads it as a list.
  modelList = lib.concatStringsSep ";" models;

  # The programs a release ships. basalt-bench is the benchmark runner and
  # basalt-device measures host-to-device copies; both are small beside the
  # engine and useful when sizing a model.
  programs = [
    "basalt"
    "basalt-bench"
    "basalt-device"
    "basalt-vision"
  ];
in
  pkgs.cudaPackages.backendStdenv.mkDerivation (finalAttrs: {
    pname = "basalt";
    inherit version;
    src = basaltSrc;
    strictDeps = true;

    # nvcc (CUDA 13) and cmake/ninja as the build tools; autoAddDriverRunpath
    # puts the NVIDIA driver's own directory on the programs' runpath, which is
    # where libcuda.so.1 comes from at run time.
    nativeBuildInputs = [
      pkgs.cmake
      pkgs.ninja
      pkgs.cudaPackages.cuda_nvcc
      pkgs.autoAddDriverRunpath
      pkgs.makeWrapper
    ];

    # cudatoolkit carries the headers find_package(CUDAToolkit) needs, the CUDA
    # runtime every program links, and the libcublas.so.13 the engine dlopens on
    # first use. pythonEnv is the server's interpreter (see .venv below).
    buildInputs = [
      pkgs.cudaPackages.cudatoolkit
      pythonEnv
    ];

    cmakeFlags = [
      "-DCMAKE_BUILD_TYPE=Release"
      "-DBASALT_MODELS=${modelList}"
      "-DBASALT_PYTHON_ENV=OFF"
      # The engine dlopens libcublas: keep the build toolkit's library folder on
      # the programs' RUNPATH, as a source build normally does (the release
      # archives turn it off because a build machine's folder means nothing
      # elsewhere; here it is our own store path).
      "-DBASALT_CUDA_RUNPATH=ON"
      # The kernels go to sm_120, which is what CMAKE_CUDA_ARCHITECTURES defaults
      # to on x86-64; named here so the card and the build cannot drift apart.
      "-DCMAKE_CUDA_ARCHITECTURES=120"
    ];

    buildFlags = ["--target"] ++ programs;

    installPhase = ''
      runHook preInstall

      # The unpacked tree (wherever stdenv put it) and the binaries cmake wrote
      # to <source>/bin. Searched for rather than assumed: the unpack directory
      # and the build directory are both under $NIX_BUILD_TOP.
      root=$(dirname "$(find "$NIX_BUILD_TOP" -maxdepth 3 -name uv.lock -type f | head -1)")
      if [[ ! -d "$root/serve" ]]; then
        echo "the Basalt source tree (serve/, uv.lock) was not found under $NIX_BUILD_TOP" >&2
        exit 1
      fi

      mkdir -p $out/bin $out/.venv/bin
      for bin in ${lib.concatStringsSep " " programs}; do
        found=$(find "$NIX_BUILD_TOP" -type f -name "$bin" | head -1)
        if [[ -z "$found" ]]; then
          echo "$bin was not built" >&2
          exit 1
        fi
        install -Dm755 "$found" "$out/bin/$bin"
      done

      # The runtime tree, as a release archive lays it out.
      cp -r "$root/serve" "$root/data" "$root/tools" "$root/docs" $out/
      cp "$root/pyproject.toml" "$root/uv.lock" "$root/LICENSE" "$root/THIRD_PARTY_LICENSES" $out/

      # `basalt serve` runs <install root>/.venv/bin/python when it is there. A
      # symlink to the Nix Python, not a venv: see the note above about the
      # externally managed interpreter.
      ln -s ${pythonEnv}/bin/python3 $out/.venv/bin/python

      # Bytecode is compiled here because the store is read-only at run time;
      # unchecked-hash keeps it valid whatever the sources' times say.
      ${pythonEnv}/bin/python3 -m compileall -q -j 0 --invalidation-mode unchecked-hash \
        $out/serve $out/tools

      # The engine and the sidecar reach libcublas through dlopen, and the server
      # through the Python above: put both on their paths whatever the loader's
      # own search decides.
      for bin in basalt basalt-vision; do
        wrapProgram "$out/bin/$bin" \
          --prefix LD_LIBRARY_PATH : "${pkgs.cudaPackages.cudatoolkit}/lib" \
          --prefix PATH : "${pythonEnv}/bin"
      done

      runHook postInstall
    '';

    meta = {
      description = "Basalt: local LLM inference engine for NVIDIA Blackwell, with an OpenAI/Anthropic-compatible server";
      homepage = "https://github.com/jesdga95/basalt";
      changelog = "https://github.com/jesdga95/basalt/blob/v${finalAttrs.version}/docs/changelog/index.md";
      license = pkgs.lib.licenses.mit;
      platforms = ["x86_64-linux"];
      mainProgram = "basalt";
    };
  })
