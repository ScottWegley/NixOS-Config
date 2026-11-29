# /pkgs/ingine.nix
#
# Ingine (satellitedown/inkling-2-mini-abliterated-ingine): a C++/CUDA inference
# engine that serves abliterated Inkling-2-Mini on a single RTX 5090 (sm_120a).
# Built from source against nixpkgs' CUDA 13 toolkit. The server binary is
# `ingine-serve`; we also bundle the hash-verified model downloader
# (scripts/download_model.py) and the serving manifest so a service can fetch/
# verify the ~20 GB pinned checkpoint without Python or PyTorch at runtime.
{
  pkgs,
  ingineSrc,
}: let
  # The CMake project lives in native/; the model downloader + manifest live at
  # the repo root. src points at native/ so cmake's project() is the build root.
  native = ingineSrc + "/native";

  version = "1.0";
in
  pkgs.cudaPackages.backendStdenv.mkDerivation {
    pname = "ingine-serve";
    inherit version;
    src = native;
    strictDeps = true;

    # nvcc (CUDA 13.4.92) + cmake/ninja as build tools; the full cudatoolkit in
    # buildInputs provides the headers and libcublasLt.so.13 that
    # find_package(CUDAToolkit) needs, and links the runtime libs with a proper RPATH.
    nativeBuildInputs = [
      pkgs.cmake
      pkgs.ninja
      pkgs.cudaPackages.cuda_nvcc
      pkgs.autoAddDriverRunpath
    ];

    buildInputs = [pkgs.cudaPackages.cudatoolkit];

    # Hard requirement: ingine's kernels are built only for Blackwell sm_120a.
    # No preset is used (the "install" preset points at a .cuda-toolkit that does
    # not exist in a Nix build); flags are passed directly instead.
    cmakeFlags = [
      "-DCMAKE_BUILD_TYPE=Release"
      "-DCMAKE_CUDA_ARCHITECTURES=120a"
      "-DINGINE_BUILD_APPS=ON"
      "-DINGINE_BUILD_TESTS=OFF"
    ];

    # Build only the server executable.
    buildFlags = ["--target" "ingine-serve"];

    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin $out/scripts

      # Locate the built server binary. nixpkgs cmake builds may use an out-of-source
      # build dir, so search the whole tree (no maxdepth).
      bin=$(find "$NIX_BUILD_TOP" -type f -name ingine-serve | head -1)
      if [[ -z "$bin" ]]; then
        echo "ingine-serve binary not found under $NIX_BUILD_TOP" >&2
        exit 1
      fi
      install -Dm755 "$bin" $out/bin/ingine-serve

      # Model downloader (hash-verified, resumable) + the pinned serving manifest.
      # download_model.py resolves its manifest relative to its own parent dir, so
      # it must sit at $out/scripts/download_model.py with $out/runtime-manifest.json.
      cp "${ingineSrc}/scripts/download_model.py" $out/scripts/
      chmod +x $out/scripts/download_model.py
      cp "${ingineSrc}/runtime-manifest.json" $out/

      runHook postInstall
    '';

    meta = {
      description = "Ingine: C++/CUDA server for abliterated Inkling-2-Mini on an RTX 5090 (sm_120a)";
      homepage = "https://github.com/satellitedown/inkling-2-mini-abliterated-ingine";
      license = pkgs.lib.licenses.mit;
      platforms = ["x86_64-linux"];
      mainProgram = "ingine-serve";
    };
  }
