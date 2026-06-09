#!/usr/bin/env bash
# Copyright 2026 Google Spack Configuration Authors
#
# Licensed under the Apache License, Version 2.0 <LICENSE-APACHE or
# https://www.apache.org/licenses/LICENSE-2.0> or the MIT license
# <LICENSE-MIT or https://opensource.org/licenses/MIT>, at your
# option.

set -euo pipefail

# ==========================================
# File Descriptor & Trap Setup
# ==========================================
exec 3>&1
exec 4>&2

log() {
    echo -e "\033[1;32m[INFO]\033[0m $1" >&3
    if [ -n "${LOG_FILE:-}" ]; then
        echo "[INFO] $1" >> "$LOG_FILE"
    fi
}
warn() {
    echo -e "\033[1;33m[WARN]\033[0m $1" >&4
    if [ -n "${LOG_FILE:-}" ]; then
        echo "[WARN] $1" >> "$LOG_FILE"
    fi
}
error() {
    echo -e "\033[1;31m[ERROR]\033[0m $1" >&4
    if [ -n "${LOG_FILE:-}" ]; then
        echo "[ERROR] $1" >> "$LOG_FILE"
    fi
    exit 1
}

trap_error() {
    local lineno=$1
    local msg=$2
    error "Script failed on line $lineno: $msg"
}
trap 'trap_error ${LINENO} "$BASH_COMMAND"' ERR

CONFIG_REPO_URL="${CONFIG_REPO_URL:-https://github.com/GoogleCloudPlatform/spack-configuration}"
CONFIG_LOCAL_PATH="${CONFIG_LOCAL_PATH:-}"

# ==========================================
# Target Definitions
# ==========================================
# Format: "target|Human Readable Name|vm_family1,vm_family2,..."
TARGET_DEFINITIONS=(
    "cascadelake|Intel Cascade Lake|c2,a2,g2,n2"
    "icelake|Intel Ice Lake|n2"
    "sapphirerapids|Intel Sapphire Rapids|c3,h3,a3,c4,n4,a4,m4"
    "emeraldrapids|Intel Emerald Rapids|c4,n4,a4,m4"
    "graniterapids|Intel Granite Rapids|c4,n4,a4,m4"
    "zen2|AMD Zen 2|c2d,t2d,n2d"
    "zen3|AMD Zen 3|c2d,t2d,n2d"
    "zen4|AMD Zen 4|c3d"
    "zen5|AMD Zen 5|c4d,n4d,h4d,z4d"
    "neoversen1|ARM Neoverse N1|t2a"
    "neoversev2|ARM Neoverse V2|c4a,n4a,m4a,a4x"
)

# ==========================================
# Core Operational Functions
# ==========================================

show_usage() {
    cat << EOF >&3
Usage: $(basename "$0") <BASE_DIRECTORY> [SPACK_REFERENCE]
Usage: $(basename "$0") -c | --cleanup <BASE_DIRECTORY>
Usage: $(basename "$0") -h | --help

Initializes, updates, or safely tears down a cluster Spack deployment.

Arguments:
  BASE_DIRECTORY    The root directory for all components. (Required)
  SPACK_REFERENCE   The Git tag, branch, or commit of Spack. (Default: v1.0.0)

Options:
  -l, --link-profile Automatically symlink the environment to /etc/profile.d/.
  -o, --owner       Set the owner and group for all generated artifacts.
                    Format as user or user:group (e.g., spackuser:hpc_admins).
  -b, --bootstrap   Auto-discover system compilers and safe external build tools
                    (cmake, gmake, tar, etc.) to skip hours of bootstrap compilation.
  -s, --stage-dir   Set a custom path for the Spack build stage to prevent
                    "out of space" errors on small OS drives (e.g., /scratch).
  --read-perm       Set default read permissions for installed Spack packages (world, group, user).
                    Default is world.
  -c, --cleanup     Purges all directories and artifacts.
  -h, --help        Show this help message and exit.

Environment Variables:
  CONFIG_LOCAL_PATH    Bypass the git clone and symlink this local directory directly
                       for custom configurations (e.g. export CONFIG_LOCAL_PATH=/tmp/my-configs)
  CONFIG_REPO_URL      Override the default GitHub URL for the configuration repository.

Examples:
  $(basename "$0") /apps v1.0.0 -l -b -s /mnt/scratch -o sysadmin:cluster_users
  CONFIG_LOCAL_PATH=/tmp/test-configs $(basename "$0") -l
EOF
    exit "${1:-0}"
}

with_retry() {
    local max_attempts=3
    local timeout=5
    local attempt=1
    local exitCode=0

    while (( attempt <= max_attempts )); do
        "$@" && return 0
        exitCode=$?
        warn "Command failed (Attempt $attempt/$max_attempts): $*"
        (( attempt++ ))
        [ $attempt -le $max_attempts ] && sleep $timeout
    done
    warn "Command failed permanently after $max_attempts attempts: $*"
    return $exitCode
}

remove_version() {
    echo "$1" | sed -E 's|.*/([^/]+)-v[0-9]{8}$|\1|'
}

check_prerequisites() {
    log "Verifying system prerequisites..."
    for cmd in git curl python3 sed awk flock chown; do
        command -v "$cmd" &>/dev/null || error "$cmd is required but not installed."
    done
}

get_absolute_path() {
    local target="$1"
    if ! mkdir -p "$target" 2>/dev/null; then
        error "Failed to create or access directory '$target'. Permission denied or read-only file system. Please provide an alternative base directory using the positional argument (e.g., ./setup.sh /my/writable/path)."
    fi
    cd "$target" && pwd
}

setup_logging() {
    local base_dir="$1"
    local log_dir="$base_dir/.logs"
    mkdir -p "$log_dir"

    local timestamp=$(date +%Y%m%d_%H%M%S)
    local log_file="$log_dir/spack_setup_${timestamp}.log"
    local latest_symlink="$log_dir/latest.log"

    ln -sf "spack_setup_${timestamp}.log" "$latest_symlink"
    find "$log_dir" -name "spack_setup_*.log" -type f -mtime +30 -delete 2>/dev/null || true

    echo "$log_file"
}

cleanup_artifacts() {
    local base_dir="$1"
    log "Starting targeted environment purge inside: $base_dir"

    exec 9>> "$base_dir/.spack_setup.lock"
    flock -n 9 || error "Environment is currently locked by another process. Cannot cleanup."

    if [ -L "/etc/profile.d/spack.sh" ]; then
        log "Removing global profile symlink..."
        if [ -w "/etc/profile.d" ]; then
            rm -f "/etc/profile.d/spack.sh"
        elif command -v sudo &>/dev/null; then
            sudo rm -f "/etc/profile.d/spack.sh" || warn "Could not remove /etc/profile.d/spack.sh. Requires sudo."
        fi
    fi

    for target in "$base_dir/spack" "$base_dir/spack-configuration" "$base_dir/spack-venv" \
                  "$base_dir/activate.sh" "$base_dir/profile_d_spack.sh" "$base_dir/.logs"; do
        if [ -e "$target" ] || [ -L "$target" ]; then
            log "Removing asset: $target"
            rm -rf "$target"
        fi
    done

    rm -f "$base_dir/.spack_setup.lock"

    if [ -d "$base_dir" ] && [ -z "$(ls -A "$base_dir" 2>/dev/null)" ]; then
        log "Base root path $base_dir is empty. Stripping container directory..."
        rmdir "$base_dir"
    fi
    log "Teardown operations completed successfully."
}

install_or_update_spack() {
    local target_dir="$1"
    local git_ref="$2"

    if [ ! -d "$target_dir" ]; then
        log "Cloning Spack repository..."
        with_retry git clone -c feature.manyFiles=true --depth 1 https://github.com/spack/spack "$target_dir"
    fi

    log "Checking out Spack reference ($git_ref)..."
    pushd "$target_dir" > /dev/null
    with_retry git fetch --depth 1 origin "$git_ref"
    git checkout FETCH_HEAD

    log "Updating setup environment scripts..."
    for ext in sh csh fish ps1; do
        if [ -f "share/spack/setup-env.${ext}" ] && [ ! -L "share/spack/setup-env.${ext}" ]; then
            mv "share/spack/setup-env.${ext}" "share/spack/setup-env.real.${ext}"
            ln -s "../../../activate.${ext}" "share/spack/setup-env.${ext}"
        fi
    done

    popd > /dev/null
}

setup_python_venv() {
    local venv_dir="$1"

    if [ ! -d "$venv_dir" ]; then
        log "Creating isolated Python virtual environment..."
        python3 -m venv "$venv_dir"
    fi

    log "Installing cloud storage dependencies into virtual environment..."
    with_retry "$venv_dir/bin/pip" install --upgrade pip || true
    with_retry "$venv_dir/bin/pip" install "google-cloud-storage>=2.0.0,<3.0.0" pyopenssl || true
}

activate_script_environment() {
    local spack_dir="$1"
    local venv_dir="$2"

    log "Activating execution context and patching Spack python hook..."
    export SPACK_PYTHON="$venv_dir/bin/python3"

    if [ -f "$spack_dir/share/spack/setup-env.real.sh" ]; then
        source "$spack_dir/share/spack/setup-env.real.sh"
    else
        source "$spack_dir/share/spack/setup-env.sh"
    fi
    source "$venv_dir/bin/activate"
}

configure_spack_cache() {
    local git_ref="$1"
    log "Configuring build cache targets..."
    if ! spack mirror list 2>/dev/null | grep -q "google_cache"; then
        spack mirror add --scope=site google_cache "gs://spack/$git_ref" || warn "Failed to add google_cache mirror. Cloud storage python module may be missing."
    fi
    spack buildcache keys --install --trust || warn "Failed to install buildcache keys. Cloud storage may be unavailable."
}

sync_custom_configs() {
    local config_dir="$1"
    local repo_url="$2"

    if [ -n "$CONFIG_LOCAL_PATH" ]; then
        log "CONFIG_LOCAL_PATH is set. Bypassing git clone and using local configs."
        if [ ! -d "$CONFIG_LOCAL_PATH" ]; then
            error "CONFIG_LOCAL_PATH ($CONFIG_LOCAL_PATH) is not a valid directory."
        fi
        if [ ! -d "$config_dir" ] && [ ! -L "$config_dir" ]; then
            ln -sf "$(get_absolute_path "$CONFIG_LOCAL_PATH")" "$config_dir"
        fi
    else
        if [ ! -d "$config_dir" ]; then
            log "Checking for custom configuration repository sync..."
            if ! with_retry git clone --depth 1 "$repo_url" "$config_dir" 2>/dev/null; then
                warn "Configuration repo not found at $repo_url. Skipping custom configs."
                return 0
            fi
        elif [ ! -L "$config_dir" ]; then
            log "Updating existing deployment configuration templates..."
            pushd "$config_dir" > /dev/null
            with_retry git pull origin main || warn "Could not pull latest config updates, using local cache."
            popd > /dev/null
        fi
    fi

    if [ -d "${config_dir}/spack-packages" ]; then
        if ! spack repo list | grep -q "${config_dir}/spack-packages"; then
            spack repo add --scope=site "${config_dir}/spack-packages"
        fi
    fi

    apply_image_specific_configs "$config_dir"
}

apply_image_specific_configs() {
    local config_dir="$1"

    if full_image_name=$(with_retry curl -s -f --connect-timeout 2 -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/image" 2>/dev/null); then
        local image_name=$(remove_version "$full_image_name")
        log "Applying platform profiles for image: $image_name"

        if [ -d "${config_dir}/image_configurations" ]; then
            for config_path in "${config_dir}/image_configurations"/*; do
                [ -d "$config_path" ] || continue
                local config_name
                config_name=$(basename "$config_path")

                if [[ "$image_name" == *"$config_name"* ]]; then
                    log "Applying configuration profile: $config_name"
                    for config_file in config.yaml concretizer.yaml; do
                        if [ -f "${config_path}/${config_file}" ]; then
                            spack config --scope=site add -f "${config_path}/${config_file}"
                        fi
                    done

                    if [ -f "${config_path}/packages.txt" ]; then
                        log "Discovering external packages from ${config_path}/packages.txt..."
                        while read -r pkg path buildable; do
                            [[ -z "$pkg" || "$pkg" == \#* ]] && continue

                            local buildable_flag=""
                            if [ "$buildable" = "false" ]; then
                                buildable_flag="--not-buildable"
                            fi

                            spack external find --scope=site $buildable_flag --path "$path" "$pkg" || warn "Could not find external package $pkg at $path"
                        done < "${config_path}/packages.txt"
                    fi
                fi
            done
        fi
    else
        warn "Metadata server unreachable. Skipping image-specific configurations."
    fi
}

generate_platform_configs() {
    local base_dir="$1"
    local config_dir="$base_dir/platform_configs"

    log "Generating platform-specific configuration sections..."
    mkdir -p "$config_dir"

    local unique_families=()
    for def in "${TARGET_DEFINITIONS[@]}"; do
        local families_csv="${def##*|}"
        for family in ${families_csv//,/ }; do
            local found=false
            for i in "${!unique_families[@]}"; do
                if [ "${unique_families[$i]}" = "$family" ]; then found=true; break; fi
            done
            if [ "$found" = false ]; then unique_families+=("$family"); fi
        done
    done

    # Build per-family configurations
    local -A family_highest_target
    local -A family_all_targets

    # Pass 1: Compute targets for each family
    for family in "${unique_families[@]}"; do
        local fam_targets=""
        local highest_target=""
        for (( idx=${#TARGET_DEFINITIONS[@]}-1 ; idx>=0 ; idx-- )); do
            local def="${TARGET_DEFINITIONS[idx]}"
            local target="${def%%|*}"
            local families_csv="${def##*|}"
            if [[ ",${families_csv}," == *",${family},"* ]]; then
                [ -z "$highest_target" ] && highest_target="$target"
                fam_targets+="$target,"

                # Add all supported fallback targets in order of most optimized to least
                case "$target" in
                    cascadelake)
                        fam_targets+="skylake_avx512,skylake,x86_64_v4,broadwell,haswell,ivybridge,x86_64_v3,sandybridge,x86_64_v2,x86_64," ;;
                    icelake)
                        fam_targets+="cascadelake,skylake_avx512,skylake,x86_64_v4,broadwell,haswell,ivybridge,x86_64_v3,sandybridge,x86_64_v2,x86_64," ;;
                    sapphirerapids)
                        fam_targets+="icelake,cascadelake,skylake_avx512,skylake,x86_64_v4,broadwell,haswell,ivybridge,x86_64_v3,sandybridge,x86_64_v2,x86_64," ;;
                    emeraldrapids|graniterapids)
                        fam_targets+="sapphirerapids,icelake,cascadelake,skylake_avx512,skylake,x86_64_v4,broadwell,haswell,ivybridge,x86_64_v3,sandybridge,x86_64_v2,x86_64," ;;
                    zen2)
                        fam_targets+="zen,x86_64_v3,x86_64_v2,x86_64," ;;
                    zen3)
                        fam_targets+="zen2,zen,x86_64_v3,x86_64_v2,x86_64," ;;
                    zen4)
                        fam_targets+="zen3,x86_64_v4,zen2,zen,x86_64_v3,x86_64_v2,x86_64," ;;
                    zen5)
                        fam_targets+="zen4,zen3,x86_64_v4,zen2,zen,x86_64_v3,x86_64_v2,x86_64," ;;
                    neoversen1|neoversev2)
                        fam_targets+="aarch64," ;;
                esac
            fi
        done
        family_highest_target["$family"]="$highest_target"
        family_all_targets["$family"]="${fam_targets%,}"
    done

    # Pass 2: Generate config files
    cat <<EOF > "$config_dir/include.yaml"
include:
  - \${SPACK_PLATFORM_FAMILY}
EOF

    for family in "${unique_families[@]}"; do
        local fam_targets="${family_all_targets[$family]}"

        if [ -n "$fam_targets" ]; then
            mkdir -p "$config_dir/$family"

            # De-duplicate the targets while preserving specific-to-generic preference order
            local unique_fam_targets
            unique_fam_targets=$(echo "$fam_targets" | tr ',' '\n' | tac | awk '!seen[$0]++' | tac | paste -sd ',' -)

            local fam_any_of="["
            local fam_prefer="["
            IFS=',' read -ra FAM_T_ARR <<< "$unique_fam_targets"
            for t in "${FAM_T_ARR[@]}"; do
                [ -z "$t" ] && continue
                fam_any_of+="\"target=$t\","
                fam_prefer+="\"$t\","
            done
            fam_any_of="${fam_any_of%,}]"
            fam_prefer="${fam_prefer%,}]"

            local compiler_prefs="[gcc]"
            local mpi_providers="[openmpi]"
            local blas_providers="[openblas]"
            local lapack_providers="[openblas]"
            local scalapack_providers="[netlib-scalapack]"
            local fftw_providers="[fftw]"

            if [[ "$fam_targets" == *"zen"* ]]; then
                compiler_prefs="[aocc, intel-oneapi-compilers-classic, intel-oneapi-compilers, gcc]"
                mpi_providers="[openmpi]"
                blas_providers="[amdblis, openblas]"
                lapack_providers="[amdlibflame, openblas]"
                scalapack_providers="[amdscalapack, netlib-scalapack]"
                fftw_providers="[amdfftw, fftw]"
            elif [[ "$fam_targets" == *"x86_64"* ]]; then
                compiler_prefs="[intel-oneapi-compilers-classic, intel-oneapi-compilers, gcc]"
                mpi_providers="[intel-oneapi-mpi, openmpi]"
                blas_providers="[intel-oneapi-mkl, openblas]"
                lapack_providers="[intel-oneapi-mkl, openblas]"
                scalapack_providers="[intel-oneapi-mkl, netlib-scalapack]"
                fftw_providers="[intel-oneapi-mkl, fftw]"
            elif [[ "$fam_targets" == *"aarch64"* ]]; then
                compiler_prefs="[acfl, gcc]"
            fi

            cat <<EOF > "$config_dir/$family/packages.yaml"
packages:
  c:
    prefer: $compiler_prefs
  cxx:
    prefer: $compiler_prefs
  fortran:
    prefer: $compiler_prefs
  all:
    providers:
      mpi: $mpi_providers
      blas: $blas_providers
      lapack: $lapack_providers
      scalapack: $scalapack_providers
      fftw-api: $fftw_providers
    require:
      - any_of: $fam_any_of
    target: $fam_prefer
EOF

            chmod -R a+rX "$config_dir/$family"
        fi
    done
}

bootstrap_system_externals() {
    local base_dir="$1"
    log "Discovering system-provided compilers..."
    spack compiler find --scope=site || warn "Failed to discover system compilers during bootstrap"

    log "Discovering safe system-provided build tools to accelerate builds..."
    local safe_externals="cmake gmake tar wget curl pkgconf m4 autoconf automake libtool perl diffutils"
    for ext in $safe_externals; do
        spack external find --scope=site "$ext" || true
    done

    # Enforce generic targets for external packages
    local generic_target
    generic_target=$(spack arch --target --family 2>/dev/null || echo "x86_64")
    local site_packages_yaml="$base_dir/spack/etc/spack/packages.yaml"
    if [ -f "$site_packages_yaml" ] && [ -n "$generic_target" ]; then
        log "Enforcing generic target '$generic_target' for discovered system externals..."
        sed -i -E "s/(- spec: [a-zA-Z0-9_@.-]+)$/\1 target=${generic_target}/" "$site_packages_yaml"
    fi
}

configure_build_stage() {
    local stage_path="$1"
    if [ -n "$stage_path" ]; then
        log "Configuring Spack to use high-capacity build stage: $stage_path"
        mkdir -p "$stage_path"
        chmod a+rwx "$stage_path"
        spack config --scope=site add "config:build_stage:['$stage_path/\$user', '~/.spack/stage']"
    fi
}

configure_spack_permissions() {
    local owner_string="$1"
    local read_perm="${2:-world}"
    log "Configuring native Spack install permissions for future artifacts..."

    if [[ "$owner_string" == *":"* ]]; then
        local group_name="${owner_string#*:}"
        if [ -n "$group_name" ]; then
            log "Tying future Spack installations to UNIX group: $group_name"
            spack config --scope=site add "packages:all:permissions:group: ${group_name}"
        fi
    fi

    spack config --scope=site add "packages:all:permissions:read: ${read_perm}"
    spack config --scope=site add "packages:all:permissions:write: user"
}

generate_activator_script() {
    local base_dir="$1"
    log "Generating user environment activator profile..."

    cat << 'EOF' > "$base_dir/activate.sh"
if [ -n "${BASH_VERSION:-}" ]; then
    SCRIPT_DIR="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
else
    SCRIPT_DIR="<BASE_DIR_PLACEHOLDER>"
fi

# Dynamically activate platform-specific configuration scopes
# We export SPACK_PLATFORM_FAMILY so that Spack can expand it at runtime.
if [ -z "${SPACK_PLATFORM_FAMILY:-}" ] && command -v curl &>/dev/null; then
    local_machine_type=$(curl -s -f --connect-timeout 2 -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/machine-type" 2>/dev/null || true)
    if [ -n "$local_machine_type" ]; then
        export SPACK_PLATFORM_FAMILY=$(basename "$local_machine_type" | cut -d'-' -f1)
    fi
fi

if [ -d "$SCRIPT_DIR/platform_configs" ]; then
    export SPACK_SYSTEM_CONFIG_PATH="$SCRIPT_DIR/platform_configs"
    export SPACK_USER_CONFIG_PATH="$HOME/.spack/\${SPACK_PLATFORM_FAMILY}"
fi

if [ -f "$SCRIPT_DIR/spack-venv/bin/python3" ]; then
    export SPACK_PYTHON="$SCRIPT_DIR/spack-venv/bin/python3"
fi

if [ -f "$SCRIPT_DIR/spack/share/spack/setup-env.real.sh" ]; then
    source "$SCRIPT_DIR/spack/share/spack/setup-env.real.sh"
elif [ -f "$SCRIPT_DIR/spack/share/spack/setup-env.sh" ]; then
    source "$SCRIPT_DIR/spack/share/spack/setup-env.sh"
fi

if [ -f "$SCRIPT_DIR/spack-venv/bin/activate" ]; then
    export VIRTUAL_ENV_DISABLE_PROMPT=1
    source "$SCRIPT_DIR/spack-venv/bin/activate"
fi
EOF

    cat << 'EOF' > "$base_dir/activate.csh"
set SCRIPT_DIR="<BASE_DIR_PLACEHOLDER>"

if (! $?SPACK_PLATFORM_FAMILY) then
    set local_machine_type=`bash -c 'curl -s -f --connect-timeout 2 -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/machine-type" 2>/dev/null | cut -d"-" -f1'`
    if ( "$local_machine_type" != "" ) then
        setenv SPACK_PLATFORM_FAMILY "$local_machine_type"
    endif
endif

if ( -d "$SCRIPT_DIR/platform_configs" ) then
    setenv SPACK_SYSTEM_CONFIG_PATH "$SCRIPT_DIR/platform_configs"
    setenv SPACK_USER_CONFIG_PATH "$HOME/.spack/$SPACK_PLATFORM_FAMILY"
endif

if ( -f "$SCRIPT_DIR/spack-venv/bin/python3" ) then
    setenv SPACK_PYTHON "$SCRIPT_DIR/spack-venv/bin/python3"
endif

if ( -f "$SCRIPT_DIR/spack/share/spack/setup-env.real.csh" ) then
    source "$SCRIPT_DIR/spack/share/spack/setup-env.real.csh"
else if ( -f "$SCRIPT_DIR/spack/share/spack/setup-env.csh" ) then
    source "$SCRIPT_DIR/spack/share/spack/setup-env.csh"
endif

if ( -f "$SCRIPT_DIR/spack-venv/bin/activate.csh" ) then
    setenv VIRTUAL_ENV_DISABLE_PROMPT 1
    source "$SCRIPT_DIR/spack-venv/bin/activate.csh"
endif
EOF

    cat << 'EOF' > "$base_dir/activate.fish"
set SCRIPT_DIR "<BASE_DIR_PLACEHOLDER>"

if not set -q SPACK_PLATFORM_FAMILY
    set local_machine_type (bash -c 'curl -s -f --connect-timeout 2 -H "Metadata-Flavor: Google" "http://metadata.google.internal/computeMetadata/v1/instance/machine-type" 2>/dev/null | cut -d"-" -f1')
    if test -n "$local_machine_type"
        set -gx SPACK_PLATFORM_FAMILY $local_machine_type
    end
end

if test -d "$SCRIPT_DIR/platform_configs"
    set -gx SPACK_SYSTEM_CONFIG_PATH "$SCRIPT_DIR/platform_configs"
    set -gx SPACK_USER_CONFIG_PATH "$HOME/.spack/$SPACK_PLATFORM_FAMILY"
end

if test -f "$SCRIPT_DIR/spack-venv/bin/python3"
    set -gx SPACK_PYTHON "$SCRIPT_DIR/spack-venv/bin/python3"
end

if test -f "$SCRIPT_DIR/spack/share/spack/setup-env.real.fish"
    source "$SCRIPT_DIR/spack/share/spack/setup-env.real.fish"
else if test -f "$SCRIPT_DIR/spack/share/spack/setup-env.fish"
    source "$SCRIPT_DIR/spack/share/spack/setup-env.fish"
end

if test -f "$SCRIPT_DIR/spack-venv/bin/activate.fish"
    set -gx VIRTUAL_ENV_DISABLE_PROMPT 1
    source "$SCRIPT_DIR/spack-venv/bin/activate.fish"
end
EOF

    cat << 'EOF' > "$base_dir/activate.ps1"
$SCRIPT_DIR = "<BASE_DIR_PLACEHOLDER>"

if (-not (Test-Path Env:SPACK_PLATFORM_FAMILY)) {
    try {
        $local_machine_type = (Invoke-RestMethod -Uri "http://metadata.google.internal/computeMetadata/v1/instance/machine-type" -Headers @{"Metadata-Flavor"="Google"} -TimeoutSec 2 -ErrorAction SilentlyContinue).Split("-")[0]
        if ($local_machine_type) {
            $env:SPACK_PLATFORM_FAMILY = $local_machine_type
        }
    } catch {}
}

if (Test-Path "$SCRIPT_DIR/platform_configs") {
    $env:SPACK_SYSTEM_CONFIG_PATH = "$SCRIPT_DIR/platform_configs"
    $env:SPACK_USER_CONFIG_PATH = "$env:HOME/.spack/$env:SPACK_PLATFORM_FAMILY"
}

if (Test-Path "$SCRIPT_DIR/spack-venv/bin/python3") {
    $env:SPACK_PYTHON = "$SCRIPT_DIR/spack-venv/bin/python3"
}

if (Test-Path "$SCRIPT_DIR/spack/share/spack/setup-env.real.ps1") {
    . "$SCRIPT_DIR/spack/share/spack/setup-env.real.ps1"
} elseif (Test-Path "$SCRIPT_DIR/spack/share/spack/setup-env.ps1") {
    . "$SCRIPT_DIR/spack/share/spack/setup-env.ps1"
}

if (Test-Path "$SCRIPT_DIR/spack-venv/bin/Activate.ps1") {
    $env:VIRTUAL_ENV_DISABLE_PROMPT = "1"
    . "$SCRIPT_DIR/spack-venv/bin/Activate.ps1"
}
EOF

    for ext in sh csh fish ps1; do
        if [ -f "$base_dir/activate.${ext}" ]; then
            sed -i "s|<BASE_DIR_PLACEHOLDER>|$base_dir|g" "$base_dir/activate.${ext}"
            chmod +x "$base_dir/activate.${ext}"
        fi
    done
}

generate_profile_d_template() {
    local base_dir="$1"
    local out_file="$base_dir/profile_d_spack.sh"
    log "Generating system-wide profile.d integration template..."

    cat << EOF > "$out_file"
# /etc/profile.d/spack.sh
if [ -f "$base_dir/activate.sh" ]; then
    if [ -n "\${BASH_VERSION:-}" ] || [ -n "\${ZSH_VERSION:-}" ] || [ -n "\${SH_VERSION:-}" ]; then
        source "$base_dir/activate.sh" >/dev/null 2>&1
    fi
fi
EOF
    chmod +x "$out_file"
}

install_global_profile() {
    local base_dir="$1"
    local source_file="$base_dir/profile_d_spack.sh"
    local target_link="/etc/profile.d/spack.sh"

    log "Attempting to create global profile.d symlink..."

    if [ -w "/etc/profile.d" ]; then
        ln -sf "$source_file" "$target_link"
        log "Global profile linked: $target_link -> $source_file"
        return 0
    elif command -v sudo &>/dev/null; then
        if sudo ln -sf "$source_file" "$target_link"; then
            log "Global profile linked (via sudo): $target_link -> $source_file"
            return 0
        fi
    fi

    warn "Failed to create symlink in /etc/profile.d (requires root/sudo)."
    return 1
}

enforce_permissions() {
    local base_dir="$1"
    local owner_string="$2"

    if [ -n "$owner_string" ]; then
        log "Transferring filesystem ownership of $base_dir to $owner_string..."
        chown -R "$owner_string" "$base_dir"
    fi

    log "Enforcing read/execute base permissions for global cluster users..."
    chmod -R a+rX "$base_dir"

    # Ensure Spack database lock is universally writable so non-root users can acquire read-locks
    mkdir -p "$base_dir/spack/opt/spack/.spack-db"
    touch "$base_dir/spack/opt/spack/.spack-db/lock"
    chmod a+rw "$base_dir/spack/opt/spack/.spack-db/lock"
}

print_final_instructions() {
    local base_dir="$1"
    local profile_linked="$2"

    cat << EOF >&3

======================================================================
✅ INITIALIZATION COMPLETE
======================================================================
Your Spack HPC environment has been successfully built at:
  $base_dir

To load this environment into your current shell manually, run:
  source $base_dir/activate.sh
EOF

    if [ "$profile_linked" = true ]; then
        cat << EOF >&3

----------------------------------------------------------------------
SYSTEM-WIDE INSTALLATION:
The environment has been successfully linked to /etc/profile.d/spack.sh.
It will automatically load for all users on their next login.
======================================================================
EOF
    else
        cat << EOF >&3

----------------------------------------------------------------------
SYSTEM-WIDE INSTALLATION:
To make this environment automatically available to ALL users upon
login, create a symlink to the generated profile.d script:

  sudo ln -s $base_dir/profile_d_spack.sh /etc/profile.d/spack.sh
======================================================================
EOF
    fi
}
# ==========================================
# Main Orchestration Loop
# ==========================================


main() {
    local cleanup_mode=false
    local link_profile=false
    local bootstrap_mode=false
    local build_stage_dir=""
    local owner_arg=""
    local base_dir_arg=""
    local spack_ref_arg=""
    local read_perm="world"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help) show_usage ;;
            -c|--cleanup) cleanup_mode=true; shift ;;
            -l|--link-profile) link_profile=true; shift ;;
            -b|--bootstrap) bootstrap_mode=true; shift ;;
            -s|--stage-dir)
                if [ -n "${2:-}" ] && [[ "${2:-}" != -* ]]; then
                    build_stage_dir="$2"
                    shift 2
                else
                    error "Flag -s/--stage-dir requires a directory path."
                fi
                ;;
            --stage-dir=*) build_stage_dir="${1#*=}"; shift 1 ;;
            --read-perm)
                if [ -n "${2:-}" ] && [[ "${2:-}" != -* ]]; then
                    read_perm="$2"
                    shift 2
                else
                    error "Flag --read-perm requires an argument (world, group, or user)."
                fi
                ;;
            --read-perm=*) read_perm="${1#*=}"; shift 1 ;;
            -o|--owner)
                if [ -n "${2:-}" ] && [[ "${2:-}" != -* ]]; then
                    owner_arg="$2"
                    shift 2
                else
                    error "Flag -o/--owner requires a user[:group] argument."
                fi
                ;;
            --owner=*) owner_arg="${1#*=}"; shift 1 ;;
            -*) error "Invalid flag option: $1" ;;
            *)
                if [ -z "$base_dir_arg" ]; then base_dir_arg="$1"
                elif [ -z "$spack_ref_arg" ]; then spack_ref_arg="$1"
                else error "Unexpected positional parameter: $1"; fi
                shift ;;
        esac
    done

    if [ -z "$base_dir_arg" ]; then
        echo -e "\033[1;31m[ERROR]\033[0m A base directory is required." >&4
        show_usage 1
    fi

    BASE_DIR=$(get_absolute_path "${base_dir_arg}")
    SPACK_REF="${spack_ref_arg:-v1.0.0}"

    check_prerequisites

    if [ "$cleanup_mode" = true ]; then
        cleanup_artifacts "$BASE_DIR"
        return 0
    fi

    exec 9>> "$BASE_DIR/.spack_setup.lock"
    if ! flock -n 9; then
        log "Another node is already configuring Spack in $BASE_DIR. Exiting gracefully."
        return 0
    fi

    umask 022

    LOG_FILE=$(setup_logging "$BASE_DIR")
    exec >> "$LOG_FILE" 2>&1
    log "Detailed installation outputs are being routed to: $LOG_FILE"

    install_or_update_spack "$BASE_DIR/spack" "$SPACK_REF"
    setup_python_venv "$BASE_DIR/spack-venv"
    activate_script_environment "$BASE_DIR/spack" "$BASE_DIR/spack-venv"

    log "Discovering system-provided compilers and registering globally..."
    if ! spack compiler find --scope=site; then
        warn "Failed to register compilers to site scope."
    fi

    configure_spack_cache "$SPACK_REF"
    sync_custom_configs "$BASE_DIR/spack-configuration" "$CONFIG_REPO_URL"

    generate_platform_configs "$BASE_DIR"
    configure_spack_permissions "$owner_arg" "$read_perm"
    configure_build_stage "$build_stage_dir"

    if [ "$bootstrap_mode" = true ]; then
        bootstrap_system_externals "$BASE_DIR"
    fi

    generate_activator_script "$BASE_DIR"
    generate_profile_d_template "$BASE_DIR"

    enforce_permissions "$BASE_DIR" "$owner_arg"

    local profile_success=false
    if [ "$link_profile" = true ]; then
        if install_global_profile "$BASE_DIR"; then
            profile_success=true
        fi
    fi

    print_final_instructions "$BASE_DIR" "$profile_success"
}

main "$@"
