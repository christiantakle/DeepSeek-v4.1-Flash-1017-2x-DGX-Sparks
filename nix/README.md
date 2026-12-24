# Optional Nix-built Docker image for DGX Spark

Build both images once on the head with Nix and flakes enabled. Both ARM64 Sparks use Docker and the NVIDIA Container Toolkit. The worker needs only the serving image unless vision placement is set to worker or auto.

| Output | What runs inside | Where to load |
| --- | --- | --- |
| `.#image` | TensorFold serving, Engram packing, token map and AOT enumeration | Both Sparks |
| `.#helper` | Python, CUDA PyTorch, Triton, image and video processing | Head |

The recipe still needs the original weights, network setup, host driver and host tools. The helper uses pinned CUDA wheels and the Blackwell assembler. The normal Dockerfile workflow remains available.

## Start from the head

Configure the recipe as usual, including `WORKER` and `MODEL_DIR`. Check the worker destinations before running preparation. The recipe mirrors model and asset directories with deletion enabled. Allow tens of GB for build inputs and free memory for compilation. The pinned Nixpkgs imports allow proprietary NVIDIA components.

From the repository root on the head, run

```sh
nix run .#serve
```

This builds both archives, loads the images, sends the serving image over SSH and runs the usual launcher. On first use the launcher prepares the model and assets. Later launches skip that step when the recipe's saved configuration matches. Use `./stop.sh` to stop, or `nix run .#serve -- restart` to restart.

* To prepare in advance without serving, run `nix run .#prepare`. Explicit preparation repeats the kernel scan even when all kernels are cached.
* To check distribution without touching weights, run `nix run .#stage`. Matching images are reused. Keep generated tags immutable.
* Text only uses `VISION=0`. The helper still runs on the head during asset generation. The default head vision placement uses the same helper. With vision enabled, `VISION_ON_WORKER=1` or `auto` stages it on the worker too.
* Weight caching happens during the first successful server load. An ordinary restart can reuse matching prepared files. Use `PREPARED_ONLY=1` only after verifying a complete manifest on each node. Missing or incompatible data can then prevent startup. Keep the original checkpoint available for recovery.
* To return to the standard build, stop the server and use `./start.sh`. Defaults separate generated asset directories by image tags. If overriding those paths, use fresh directories after changing images.

Review redistribution terms before sharing binaries.

## Maintenance

The source check reads the TensorFold and Zig defaults in `scripts/config.sh` and the xgrammar pins in `zig/Dockerfile`. A pin change requires a review of `nix/tensorfold-engine.nix`. The Nix build uses Zig 0.17.1 with Nix libc integration in place of the Docker build's 0.17.0. The grammar build uses the verified source revision because the fetched source omits Git metadata.

Run `nix flake check` on ARM64 to check the patches, runtime and image. Pinned inputs do not guarantee byte-identical CUDA and Zig output on different hosts. Copying one verified archive avoids differences between independent compilations.

For binary inspection without Docker, build the same runtime with `nix build --out-link result-runtime .#runtime` and run `./result-runtime/bin/tensorfold-runtime-check`. This does not install services.
