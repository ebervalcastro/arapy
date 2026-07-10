#!/usr/bin/env bash
# shellcheck disable=SC2059
# ==============================================================================
# Arapy is a high-performance, stream-oriented partition backup and restoration
# engine designed to safeguard disk architectures with maximum I/O efficiency.
# Operating via a sidecar dual-file system, it separates large data streams from
# metadata, allowing instantaneous configuration reads and native validation.
# To maximize storage device lifespans and avoid heavy disk write operations,
# it creates an on-the-fly virtual RAM pipe to fork cryptographic checksumming
# concurrently while executing data compression. Arapy features intelligent
# partclone block allocation alongside low-level bit-to-bit fallback handlers,
# full execution simulation capabilities, dynamic hardware-adaptive tuning,
# and resilient multilingual native environment switching.
#
# Copyright (C) 2026 Eberval Oliveira Castro
# SPDX-License-Identifier: GPL-3.0-or-later
# ==============================================================================

# Enable strict error trapping for structural stability
set -e
set -u
set -o pipefail

# --- PRODUCTION VERSION ENGINE ---
ARAPY_VERSION="1.0.0"

# --- CORE PATHWAY DEFAULTS ---
CONFIG_FILE="/etc/arapy/arapy.conf"
DEST_DIR="/tmp/backups"
LOG_FILE="/var/log/arapy.log"
FILENAME_PREFIX="arapy-backup"
DATE_FORMAT="%Y%m%d_%H%M%S"
LOCK_FILE="/run/arapy.lock"

# --- MINIMUM DEPENDENCY VERSIONS CORE MATRIX ---
MIN_ZSTD_VER="1.4.0"
MIN_PARTCLONE_VER="0.3.0"

# --- RUNTIME OPTIMIZATION PROPERTIES ---
COMPRESS_LEVEL=3
MAX_THREADS=0
FORCE_BUFFER_SIZE=""
QUIET_MODE=false
DRY_RUN=false

# --- GLOBAL SECURITY VOLATILES ---
TMP_FIFO=""
TMP_RES=""
LOCK_FD=""
hash_pid=""

# ------------------------------------------------------------------------------
# DEFAULT LOCALE MATRIX (ENGLISH NATIVE RIGID BACKPLANE)
# ------------------------------------------------------------------------------
load_default_locale() {
    # shellcheck disable=SC2034
    {
        MSG_INFO="INFO"
        MSG_ERR="ERROR"
        MSG_WARN="WARNING"
        MSG_REQ_ROOT="[*] Elevated privileges required. Re-executing with sudo..."
        MSG_DEP_MISSING="Essential dependency missing: %s"
        MSG_VER_OUTDATED="Dependency %s version (%s) is below minimum required version (%s)"
        MSG_PART_INVALID="Invalid or missing partition target: %s"
        MSG_BACKUP_START="Starting BACKUP of %s (%s)\n  Stream destination: %s"
        MSG_SMART_MODE="Smart Mode active: Using %s (allocated blocks only)."
        MSG_TOOL_MISSING="Warning: %s missing. Fallback engine active: 'dd' (Bit-to-bit copy - slower)."
        MSG_EXEC_CLONE="Executing real-time cloning, compression, and hashing simultaneously..."
        MSG_BACKUP_SUCCESS="Backup completed with absolute success!"
        MSG_META_SEALED="Metadata and integrity cryptographically sealed in: %s"
        MSG_IMG_NOT_FOUND="Binary image file missing: %s"
        MSG_META_FOUND="Metadata descriptor loaded. Original Engine: %s | Sealed under v%s"
        MSG_META_MISSING="Critical metadata file descriptor (.info) not found: %s"
        MSG_SIZE_ERR="Critical Failure: Target partition (%s bytes) is smaller than original source (%s bytes)!"
        MSG_SHA_VERIFY="Evaluating cryptographic checksum (SHA256) via streaming..."
        MSG_SHA_PASS="Integrity authentication verified: OK."
        MSG_SHA_FAIL="CRITICAL: Checksum verification failed! File is corrupted or modified."
        MSG_RESTORE_WARN_1="==================================================================="
        MSG_RESTORE_WARN_2=" WARNING: ALL DATA ON PARTITION %s WILL BE PERMANENTLY ERASED"
        MSG_RESTORE_WARN_3=" Target Source Image: %s"
        MSG_RESTORE_PROMPT="Are you absolutely sure you want to proceed? [y/N]: "
        MSG_CANCELLED="Action aborted by the user."
        MSG_EXEC_RESTORE="Feeding disk bus with decompressed block streams..."
        MSG_RESTORE_SUCCESS="Restore completed with absolute success!"
        MSG_PARAM_UNKNOWN="Illegal CLI parameter detected: %s"
        MSG_ERR_NO_ACTION="Missing action directive. Specify '-a backup' or '-a restore'."
        MSG_ERR_NO_SOURCE="Specify the source partition block target (-s)"
        MSG_ERR_NO_DEST="Specify the destination storage path (-d or pre-set in configuration)"
        MSG_ERR_NO_IMG="Specify the target descriptor .info metadata path (-i)"
        MSG_LOCK_ERR="Critical Error: Another instance of Arapy is currently running."

        # CLI Manual Interface Help Strings
        MSG_HELP_HEADER="   ARAPY - High-Performance Partition Cloning System"
        MSG_HELP_USAGE="Usage: %s [OPTIONS]"
        MSG_HELP_GEN="General System Directives:"
        MSG_HELP_ACT="  -a, --action    Target action routine: 'backup' or 'restore'"
        MSG_HELP_SRC="  -s, --source    Target block partition device (Source for backup / Destination for restore)"
        MSG_HELP_CONF="  -c, --config    Path to override arapy.conf runtime variables (Optional)"
        MSG_HELP_BK_SPEC="Backup Core Parameters:"
        MSG_HELP_DEST="  -d, --dest      Directory context path where the image matrix will be saved"
        MSG_HELP_RS_SPEC="Restore Core Parameters:"
        MSG_HELP_IMG="  -i, --image     Full structural path to the source descriptor .info file"
        MSG_HELP_FLAGS="Optional Engineering Flags:"
        MSG_HELP_TEST="  -t, --test      Activates Simulation/Dry-Run pipeline modeling"
        MSG_HELP_EX="Deployment Examples:"

        # Pipeline Simulation Output Strings
        MSG_DRY_INTERCEPT="[DRY-RUN] Intercepting execution stream via Virtual FIFO RAM Pipeline -> Creating %s and %s"
        MSG_DRY_INTEGRITY="[DRY-RUN] Simulating cryptographic checksum validation pipeline: Success."
        MSG_DRY_PROMPT="[DRY-RUN] Suppressing user interactive confirmation prompt."
        MSG_DRY_EXEC_PC="[DRY-RUN] zstdcat %s | %s | partclone.restore -O %s -d0"
        MSG_DRY_EXEC_DD="[DRY-RUN] zstdcat %s | %s | dd of=%s bs=4M status=none"
    }
}

# ------------------------------------------------------------------------------
# AUDIT LOGGING MODULE
# ------------------------------------------------------------------------------
log() {
    local type="$1"
    local message="[$type] $2"

    if [[ "${QUIET_MODE}" != true ]]; then
        printf "%s\n" "${message}"
    fi

    if [[ -n "${LOG_FILE}" ]]; then
        mkdir -p "$(dirname "${LOG_FILE}")"
        printf "%s %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "${message}" >>"${LOG_FILE}"
    fi
}

error_exit() {
    log "${MSG_ERR}" "$1"
    exit 1
}

# ------------------------------------------------------------------------------
# CLEANUP AND SIGNALS HANDLER
# ------------------------------------------------------------------------------
cleanup() {
    trap - EXIT INT TERM

    if [[ -n "${hash_pid}" ]] && kill -0 "${hash_pid}" 2>/dev/null; then
        kill "${hash_pid}" 2>/dev/null || true
    fi

    [[ -n "${TMP_FIFO}" && -p "${TMP_FIFO}" ]] && rm -f "${TMP_FIFO}"
    [[ -n "${TMP_RES}" && -f "${TMP_RES}" ]] && rm -f "${TMP_RES}"

    if [[ -n "${LOCK_FD}" ]]; then
        flock -u "${LOCK_FD}" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

# ------------------------------------------------------------------------------
# ENVIRONMENT HARDENING & LOCALIZATION
# ------------------------------------------------------------------------------
check_privileges() {
    if [[ "${EUID}" -ne 0 ]]; then
        printf "%s\n" "${MSG_REQ_ROOT}"
        exec sudo "$0" "$@"
    fi
}

acquire_lock() {
    touch "${LOCK_FILE}"
    exec {LOCK_FD}>"${LOCK_FILE}"
    if ! flock -n "${LOCK_FD}"; then
        error_exit "${MSG_LOCK_ERR}"
    fi
}

load_localization() {
    load_default_locale
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    if [[ -n "${UI_LANG:-}" ]]; then
        if [[ "${UI_LANG}" =~ ^[a-zA-Z_]+$ ]]; then
            if [[ -f "${script_dir}/${UI_LANG}.sh" ]]; then
                # shellcheck source=/dev/null
                source "${script_dir}/${UI_LANG}.sh"
            elif [[ -f "${UI_LANG}" ]]; then
                # shellcheck source=/dev/null
                source "${UI_LANG}"
            fi
        fi
    fi
}

version_compare_ge() {
    # Returns 0 if $1 >= $2 using clean version sorting
    printf "%s\n%s" "$1" "$2" | sort -V -C
}

check_dependencies() {
    local deps=("zstd" "blkid" "blockdev" "sha256sum" "tee" "mkfifo" "awk" "mktemp" "flock")
    for cmd in "${deps[@]}"; do
        if ! command -v "${cmd}" &>/dev/null; then
            local err_msg
            printf -v err_msg "%s" "$(printf "${MSG_DEP_MISSING}" "${cmd}")"
            error_exit "${err_msg}"
        fi
    done

    # Validate zstd binary baseline version constraints
    local zstd_v
    zstd_v=$(zstd --version | awk '{print $1}' | sed 's/v//g' | grep -E -o '[0-9]+\.[0-9]+\.[0-9]+' | head -n1)
    if ! version_compare_ge "${zstd_v}" "${MIN_ZSTD_VER}"; then
        local err_ver
        printf -v err_ver "%s" "$(printf "${MSG_VER_OUTDATED}" "zstd" "${zstd_v}" "${MIN_ZSTD_VER}")"
        error_exit "${err_ver}"
    fi
}

detect_hardware() {
    if [[ "${MAX_THREADS}" -gt 0 ]]; then
        ZSTD_THREADS="${MAX_THREADS}"
    else
        ZSTD_THREADS="0"
    fi

    if [[ -n "${FORCE_BUFFER_SIZE:-}" ]]; then
        ZSTD_BUFFER="${FORCE_BUFFER_SIZE}"
    else
        local ram_kb
        ram_kb=$(grep MemTotal /proc/meminfo | awk '{print $2}')
        local ram_gb=$((ram_kb / 1024 / 1024))
        if [[ ${ram_gb} -ge 16 ]]; then
            ZSTD_BUFFER="256M"
        elif [[ ${ram_gb} -ge 8 ]]; then
            ZSTD_BUFFER="128M"
        else
            ZSTD_BUFFER="64M"
        fi
    fi
}

# ------------------------------------------------------------------------------
# SAFE DECLARATIVE METADATA PARSER
# ------------------------------------------------------------------------------
parse_info_field() {
    local target_file="$1"
    local targeted_key="$2"
    if [[ -f "${target_file}" ]]; then
        sed -n "s/^${targeted_key}=\"\(.*\)\"/\1/p" "${target_file}"
    fi
}

# ------------------------------------------------------------------------------
# BACKUP ENGINE (UNIVERSAL CRYPTOGRAPHIC NAMED PIPE STREAM)
# ------------------------------------------------------------------------------
do_backup() {
    local source_part="$1"
    local dest_dir="$2"

    if [[ ! -b "${source_part}" ]]; then
        local err_part
        printf -v err_part "%s" "$(printf "${MSG_PART_INVALID}" "${source_part}")"
        error_exit "${err_part}"
    fi
    mkdir -p "${dest_dir}"

    local raw_fs
    raw_fs=$(blkid -s TYPE -o value "${source_part}" || echo "unknown")
    local fs_type="unknown"
    if [[ "${raw_fs}" =~ ^[a-zA-Z0-9_.-]+$ ]]; then
        fs_type="${raw_fs}"
    fi

    local timestamp
    timestamp=$(date +"${DATE_FORMAT}")
    local base_path="${dest_dir}/${FILENAME_PREFIX}_${fs_type}_${timestamp}"
    local image_file="${base_path}.img.zst"
    local info_file="${base_path}.info"

    local start_msg
    printf -v start_msg "%s" "$(printf "${MSG_BACKUP_START}" "${source_part}" "${fs_type}" "${image_file}")"
    log "${MSG_INFO}" "${start_msg}"

    local use_partclone="false"
    local pc_tool="partclone.${fs_type}"
    [[ "${fs_type}" == "vfat" ]] && pc_tool="partclone.fat32"

    if [[ "${fs_type}" =~ ^(ext4|ntfs|btrfs|xfs|vfat|msdos)$ ]] && command -v "${pc_tool}" &>/dev/null; then
        # Validate baseline partclone constraints before spawning smart arrays
        local pc_v
        pc_v=$("${pc_tool}" --version 2>&1 | grep -E -o '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo "0.0.0")
        if version_compare_ge "${pc_v}" "${MIN_PARTCLONE_VER}"; then
            use_partclone="true"
            local smart_msg
            printf -v smart_msg "%s" "$(printf "${MSG_SMART_MODE}" "${pc_tool}")"
            log "${MSG_INFO}" "${smart_msg}"
        else
            local tool_warn
            printf -v tool_warn "%s" "$(printf "${MSG_TOOL_MISSING}" "${pc_tool}")"
            log "${MSG_WARN}" "${tool_warn}"
        fi
    else
        local tool_warn2
        printf -v tool_warn2 "%s" "$(printf "${MSG_TOOL_MISSING}" "${pc_tool}")"
        log "${MSG_WARN}" "${tool_warn2}"
    fi

    local total_bytes
    total_bytes=$(blockdev --getsize64 "${source_part}")

    local progress_cmd="cat"
    if command -v pv &>/dev/null && [[ "${QUIET_MODE}" != true ]]; then
        progress_cmd="pv -s $total_bytes -p -t -e -r -b"
    fi

    detect_hardware
    log "${MSG_INFO}" "${MSG_EXEC_CLONE}"

    local calculated_hash
    if [[ "${DRY_RUN}" == true ]]; then
        local dry_bk
        printf -v dry_bk "%s" "$(printf "${MSG_DRY_INTERCEPT}" "$(basename "${image_file}")" "$(basename "${info_file}")")"
        printf "%s\n" "${dry_bk}"
        calculated_hash="0000000000000000000000000000000000000000000000000000000000000000"
    else
        TMP_FIFO=$(mktemp -u -t arapy_fifo_XXXXXXXXXX)
        TMP_RES=$(mktemp -t arapy_res_XXXXXXXXXX)
        mkfifo "${TMP_FIFO}"
        chmod 600 "${TMP_RES}"

        sha256sum "${TMP_FIFO}" | awk '{print $1}' >"${TMP_RES}" &
        hash_pid=$!

        if [[ "${use_partclone}" == "true" ]]; then
            "${pc_tool}" -c -s "${source_part}" -d0 | ${progress_cmd} | zstd -T${ZSTD_THREADS} -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} |
                tee "${TMP_FIFO}" >"${image_file}"
        else
            dd if="${source_part}" bs=4M status=none | ${progress_cmd} | zstd -T${ZSTD_THREADS} -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} |
                tee "${TMP_FIFO}" >"${image_file}"
        fi

        wait "${hash_pid}"
        calculated_hash=$(cat "${TMP_RES}")

        rm -f "${TMP_FIFO}" "${TMP_RES}"
        TMP_FIFO="" TMP_RES="" hash_pid=""
    fi

    cat <<EOF >"${info_file}"
ARAPY_VERSION="${ARAPY_VERSION}"
SOURCE="${source_part}"
FSTYPE="${fs_type}"
SOURCE_SIZE_BYTES="${total_bytes}"
TOOL="$([[ "${use_partclone}" == "true" ]] && echo "partclone" || echo "dd")"
DATE="${timestamp}"
IMAGE_SHA256="${calculated_hash}"
EOF

    log "${MSG_INFO}" "${MSG_BACKUP_SUCCESS}"
    local seal_msg
    printf -v seal_msg "%s" "$(printf "${MSG_META_SEALED}" "$(basename "${info_file}")")"
    log "${MSG_INFO}" "${seal_msg}"
}

# ------------------------------------------------------------------------------
# RESTORE ENGINE (RESTORATION BLOCK INJECTION ENGINE)
# ------------------------------------------------------------------------------
do_restore() {
    local target_part="$1"
    local info_file="$2"

    if [[ ! -b "${target_part}" ]]; then
        local err_t_part
        printf -v err_t_part "%s" "$(printf "${MSG_PART_INVALID}" "${target_part}")"
        error_exit "${err_t_part}"
    fi

    if [[ ! -f "${info_file}" ]]; then
        local err_m_miss
        printf -v err_m_miss "%s" "$(printf "${MSG_META_MISSING}" "${info_file}")"
        error_exit "${err_m_miss}"
    fi

    local rst_version
    rst_version=$(parse_info_field "${info_file}" "ARAPY_VERSION")
    local rst_size
    rst_size=$(parse_info_field "${info_file}" "SOURCE_SIZE_BYTES")
    local rst_tool
    rst_tool=$(parse_info_field "${info_file}" "TOOL")
    local rst_hash
    rst_hash=$(parse_info_field "${info_file}" "IMAGE_SHA256")

    [[ "${rst_tool}" =~ ^(partclone|dd)$ ]] || error_exit "Malicious or invalid engine configuration parsed."
    [[ "${rst_size}" =~ ^[0-9]+$ ]] || error_exit "Malicious or invalid boundary parameters parsed."

    local base_path="${info_file%.info}"
    local image_file="${base_path}.img.zst"

    if [[ ! -f "${image_file}" ]]; then
        local no_img_err
        printf -v no_img_err "%s" "$(printf "${MSG_IMG_NOT_FOUND}" "${image_file}")"
        error_exit "${no_img_err}"
    fi

    local meta_msg
    printf -v meta_msg "%s" "$(printf "${MSG_META_FOUND}" "${rst_tool}" "${rst_version}")"
    log "${MSG_INFO}" "${meta_msg}"

    local target_size
    target_size=$(blockdev --getsize64 "${target_part}")
    if [[ $target_size -lt $rst_size ]]; then
        local size_err
        printf -v size_err "%s" "$(printf "${MSG_SIZE_ERR}" "${target_size}" "${rst_size}")"
        error_exit "${size_err}"
    fi

    if [[ -n "${rst_hash}" && "${rst_hash}" != "none" ]]; then
        local verify_msg
        printf -v verify_msg "%s" "$(printf "${MSG_SHA_VERIFY}" "SHA256")"
        log "${MSG_INFO}" "${verify_msg}"

        if [[ "${DRY_RUN}" == true ]]; then
            printf "%s\n" "${MSG_DRY_INTEGRITY}"
        else
            local current_hash
            current_hash=$(sha256sum "${image_file}" | awk '{print $1}')
            if [[ "${current_hash}" != "${rst_hash}" ]]; then
                error_exit "${MSG_SHA_FAIL}"
            fi
            log "${MSG_INFO}" "${MSG_SHA_PASS}"
        fi
    fi

    if [[ "${QUIET_MODE}" != true ]]; then
        printf "%s\n" "${MSG_RESTORE_WARN_1}"
        printf "%s\n" "$(printf "${MSG_RESTORE_WARN_2}" "${target_part}")"
        printf "%s\n" "$(printf "${MSG_RESTORE_WARN_3}" "$(basename "${image_file}")")"
        printf "%s\n" "${MSG_RESTORE_WARN_1}"

        local confirm
        if [[ "${DRY_RUN}" == true ]]; then
            printf "%s\n" "${MSG_DRY_PROMPT}"
            confirm="y"
        else
            read -r -p "${MSG_RESTORE_PROMPT}" confirm
        fi
        [[ "${confirm}" =~ ^[yYsSsSoO]$ ]] || error_exit "${MSG_CANCELLED}"
    fi

    log "${MSG_INFO}" "${MSG_EXEC_RESTORE}"

    local progress_cmd="cat"
    if command -v pv &>/dev/null && [[ "${QUIET_MODE}" != true ]]; then
        progress_cmd="pv -s $rst_size -p -t -e -r -b"
    fi

    if [[ "${DRY_RUN}" == true ]]; then
        if [[ "${rst_tool}" == "partclone" ]]; then
            local dry_pc
            printf -v dry_pc "%s" "$(printf "${MSG_DRY_EXEC_PC}" "${image_file}" "${progress_cmd}" "${target_part}")"
            printf "%s\n" "${dry_pc}"
        else
            local dry_dd
            printf -v dry_dd "%s" "$(printf "${MSG_DRY_EXEC_DD}" "${image_file}" "${progress_cmd}" "${target_part}")"
            printf "%s\n" "${dry_dd}"
        fi
    else
        if [[ "${rst_tool}" == "partclone" ]]; then
            zstdcat "${image_file}" | partclone.restore -O "${target_part}" -d0
        else
            zstdcat "${image_file}" | dd of="${target_part}" bs=4M status=none
        fi
    fi

    log "${MSG_INFO}" "${MSG_RESTORE_SUCCESS}"
}

# ------------------------------------------------------------------------------
# DISPLAY HELPER INTERFACE MODULE
# ------------------------------------------------------------------------------
show_help() {
    printf "%s\n" "${MSG_RESTORE_WARN_1}"
    printf "%s\n" "${MSG_HELP_HEADER}"
    printf "%s\n" "${MSG_RESTORE_WARN_1}"
    printf "%s\n\n" "$(printf "${MSG_HELP_USAGE}" "$0")"
    printf "%s\n" "${MSG_HELP_GEN}"
    printf "%s\n" "${MSG_HELP_ACT}"
    printf "%s\n" "${MSG_HELP_SRC}"
    printf "%s\n\n" "${MSG_HELP_CONF}"
    printf "%s\n" "${MSG_HELP_BK_SPEC}"
    printf "%s\n\n" "${MSG_HELP_DEST}"
    printf "%s\n" "${MSG_HELP_RS_SPEC}"
    printf "%s\n\n" "${MSG_HELP_IMG}"
    printf "%s\n" "${MSG_HELP_FLAGS}"
    printf "%s\n\n" "${MSG_HELP_TEST}"
    printf "%s\n" "${MSG_HELP_EX}"
    printf "  Backup:  %s -a backup -s /dev/nvme0n1p3\n" "$0"
    printf "  Restore: %s -a restore -s /dev/nvme0n1p3 -i /path/to/backup.info\n" "$0"
    printf "%s\n" "${MSG_RESTORE_WARN_1}"
}

# ------------------------------------------------------------------------------
# ENTRY POINT INTERFACE CLI
# ------------------------------------------------------------------------------
main() {
    check_privileges "$@"

    # HARDENED PATHWAY NORMALIZATION: Prevents hijacked binaries execution contexts
    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

    acquire_lock
    load_default_locale

    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    if [[ -f "${script_dir}/arapy.conf" ]]; then
        # shellcheck source=/dev/null
        source "${script_dir}/arapy.conf"
    fi
    if [[ -f "${CONFIG_FILE}" ]]; then
        # shellcheck source=/dev/null
        source "${CONFIG_FILE}"
    fi

    load_localization
    check_dependencies

    local action="" source_part="" custom_dest="" input_file=""

    while [[ "$#" -gt 0 ]]; do
        case $1 in
        -a | --action)
            if [[ "$2" =~ ^(backup|restore)$ ]]; then
                action="$2"
            else
                error_exit "Illegal action switch parameter provided."
            fi
            shift
            ;;
        -s | --source)
            source_part="$2"
            shift
            ;;
        -d | --dest)
            custom_dest="$2"
            shift
            ;;
        -i | --image)
            input_file="$2"
            shift
            ;;
        -t | --test) DRY_RUN=true ;;
        -h | --help)
            show_help
            exit 0
            ;;
        *)
            local illegal_err
            printf -v illegal_err "%s" "$(printf "${MSG_PARAM_UNKNOWN}" "$1")"
            error_exit "${illegal_err}"
            ;;
        esac
        shift
    done

    [[ -n "${custom_dest}" ]] && DEST_DIR="${custom_dest}"

    case "${action}" in
    backup)
        [[ -z "${source_part}" ]] && error_exit "${MSG_ERR_NO_SOURCE}"
        do_backup "${source_part}" "${DEST_DIR}"
        ;;
    restore)
        [[ -z "${source_part}" ]] && error_exit "${MSG_ERR_NO_SOURCE}"
        [[ -z "${input_file}" ]] && error_exit "${MSG_ERR_NO_IMG}"
        do_restore "${source_part}" "${input_file}"
        ;;
    *)
        show_help
        exit 0
        ;;
    esac
}

main "$@"
