# Google Spack Configuration Agent Guidelines

This file contains rules and context for AI agents working on the `spack-configuration` repository.

## Project Context
This repository contains scripts and configurations for deploying and configuring Spack optimally on Google Cloud Platform (GCP). The primary entrypoint is `setup.sh`.

The goal is to automatically configure Spack to leverage the best available microarchitectures, compilers, and mathematical libraries based on the detected hardware (Intel, AMD, ARM).

## Key Files
- `setup.sh`: The main deployment script. It handles downloading Spack, setting up a Python virtual environment, detecting the system architecture, and generating optimal Spack configuration files.
- `SETUP_IMPROVEMENTS.md`: A tracker for technical debt and future refactoring tasks. Agents should consult and update this file when proposing architectural changes.

## General Rules & Guidelines
1. **Never Pollute System Scopes:** Do not attempt to write Spack configurations to `/etc/spack` or `~/.spack` directly. Instead, generate configs within the workspace (`$BASE_DIR/platform_configs/$family`) and use `SPACK_SYSTEM_CONFIG_PATH` to isolate the environment.
2. **Preserve Target Ordering:** `setup.sh` uses a reverse-chronological loop to deduplicate and order architecture targets (e.g., `sapphirerapids` -> `icelake` -> `cascadelake` -> `x86_64_v4` -> ...). Do not alter this deduplication logic, as it ensures Spack's concretizer prefers the most optimized microarchitecture first.
3. **Provider Preferences:** When defining providers in `packages.yaml` configurations, adhere to the following established priorities. Note that compiler preferences must use language virtuals (`c`, `cxx`, `fortran`) instead of the deprecated `all: compiler:` block:
   - **Intel (`x86_64`)**: Prefer Intel compilers (`intel-oneapi-compilers-classic`, `intel-oneapi-compilers`), Intel MPI (`intel-oneapi-mpi`), and Intel MKL (`intel-oneapi-mkl`) over open-source equivalents.
   - **AMD (`zen`)**: Prefer AMD's AOCC compiler (`aocc`), followed by Intel compilers (`intel-oneapi-compilers-classic`, `intel-oneapi-compilers`), then `gcc`. Prefer AMD-optimized math libraries (`amdblis`, `amdlibflame`, `amdscalapack`, `amdfftw`) before falling back.
   - **ARM (`aarch64`)**: Prefer ARM compilers (`acfl`) and open-source math libraries (`openblas`, `netlib-scalapack`, `fftw`).
4. **Style and Formatting:** Maintain clean bash code. Ensure there are no trailing whitespaces on any lines in `setup.sh`.
5. **Safe Externals:** When discovering system externals via `spack external find`, explicitly append a generic `target=` constraint (e.g., `target=x86_64`) to the generated specs to prevent microarchitecture leakage from the host system into the Spack environment.
