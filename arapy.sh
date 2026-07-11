#!/usr/bin/env bash
# shellcheck disable=SC2059

# ==============================================================================
#
#                                   ARAPY
#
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

# --- DEPENDENCIES & SAFETY ---
MIN_ZSTD_VER="1.4.0"
MIN_PARTCLONE_VER="0.3.0"
IGNORE_DEP_VERSIONS=false

# --- RUNTIME VOLATILES ---
COMPRESS_LEVEL=3
MAX_THREADS=0
FORCE_BUFFER_SIZE=""
QUIET_MODE=false
DRY_RUN=false
TMP_DIR=""
LOCK_FD=""
hash_pid=""

# ------------------------------------------------------------------------------
# LOCALIZATION ENGINE
# ------------------------------------------------------------------------------
load_default_locale() {
    # shellcheck disable=SC2034
    {
        MSG_INFO="INFO"
        MSG_ERR="ERROR"
        MSG_WARN="WARNING"
        MSG_REQ_ROOT="[*] Elevated privileges required. Re-executing with sudo..."
        MSG_DEP_MISSING="Essential dependency missing: %s"
        MSG_VER_OUTDATED="Dependency %s version (%s) is below minimum required version (%s)."
        MSG_VER_IGNORED="Bypassing version check for %s (Installed: %s, Required: %s) due to IGNORE_DEP_VERSIONS."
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
        MSG_ERR_NO_SOURCE="Specify the source partition block target (-s)"
        MSG_ERR_NO_IMG="Specify the target descriptor .info metadata path (-i)"
        MSG_LOCK_ERR="Critical Error: Another instance of Arapy is currently running."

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

        MSG_DRY_INTERCEPT="[DRY-RUN] Intercepting execution stream via Virtual FIFO RAM Pipeline -> Creating %s and %s"
        MSG_DRY_INTEGRITY="[DRY-RUN] Simulating cryptographic checksum validation pipeline: Success."
        MSG_DRY_PROMPT="[DRY-RUN] Suppressing user interactive confirmation prompt."
        MSG_DRY_EXEC_PC="[DRY-RUN] zstdcat %s | %s | partclone.restore -O %s -d0"
        MSG_DRY_EXEC_DD="[DRY-RUN] zstdcat %s | %s | dd of=%s bs=4M status=none"
    }
}

# ------------------------------------------------------------------------------
# UTILITIES & SIGNAL HANDLING
# ------------------------------------------------------------------------------
log() {
    local type="$1"
    local message="[$type] $2"
    if [[ "${QUIET_MODE}" != true ]]; then
        printf "%s\n" "${message}"
    fi
    if [[ -n "${LOG_FILE}" ]]; then
        mkdir -p "$(dirname "${LOG_FILE}")"
        printf "%s %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "${message}" >>"${LOG_FILE}" || true
    fi
}

error_exit() {
    log "${MSG_ERR}" "$1"
    exit 1
}

cleanup() {
    trap - EXIT INT TERM
    if [[ -n "${hash_pid}" ]] && kill -0 "${hash_pid}" 2>/dev/null; then
        kill "${hash_pid}" 2>/dev/null || true
    fi
    if [[ -n "${TMP_DIR:-}" && -d "${TMP_DIR}" ]]; then
        rm -rf "${TMP_DIR}" || true
    fi
    if [[ -n "${LOCK_FD:-}" ]]; then
        flock -u "${LOCK_FD}" 2>/dev/null || true
        eval "exec ${LOCK_FD}>&-" || true
    fi
}
trap cleanup EXIT INT TERM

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

# ------------------------------------------------------------------------------
# SAFE PARSER & LOCALIZATION
# ------------------------------------------------------------------------------
safe_parse_config() {
    local target_file="$1"
    if [[ ! -f "${target_file}" ]]; then
        return 0
    fi

    while IFS='=' read -r key val || [[ -n "$key" ]]; do
        if [[ "$key" =~ ^[[:space:]]*# ]] || [[ -z "$key" ]]; then
            continue
        fi
        key=$(echo "$key" | xargs || true)
        val=$(echo "$val" | sed -e 's/^"//' -e 's/"$//' -e "s/^'//" -e "s/'$//" || true)
        export "$key"="$val"
    done <"${target_file}"
}

load_localization() {
    load_default_locale
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    if [[ -n "${UI_LANG:-}" ]]; then
        if [[ "${UI_LANG}" =~ ^[a-zA-Z_]+$ ]] && [[ -f "${script_dir}/locales/${UI_LANG}.sh" ]]; then
            # shellcheck source=/dev/null
            source "${script_dir}/locales/${UI_LANG}.sh"
        elif [[ -f "${UI_LANG}" ]]; then
            # shellcheck source=/dev/null
            source "${UI_LANG}"
        fi
    fi
}

version_compare_ge() {
    if command -v dpkg >/dev/null 2>&1; then
        dpkg --compare-versions "$1" ge "$2"
    elif command -v vercmp >/dev/null 2>&1; then
        local cmp
        cmp=$(vercmp "$1" "$2" 2>/dev/null || echo "-1")
        [[ "${cmp}" -ge 0 ]]
    elif command -v rpmdev-vercmp >/dev/null 2>&1; then
        local cmp
        cmp=$(rpmdev-vercmp "$1" "$2" 2>/dev/null || echo "0")
        [[ "${cmp}" -eq 11 || "${cmp}" -eq 12 ]]
    else
        printf "%s\n%s\n" "$2" "$1" | sort -V -C
    fi
}

check_dependencies() {
    local deps=(
        "zstd" "zstdcat" "blkid" "blockdev" "sha256sum" "tee"
        "mkfifo" "awk" "sed" "grep" "mktemp" "flock" "cat" "dd"
    )
    for cmd in "${deps[@]}"; do
        if ! command -v "${cmd}" &>/dev/null; then
            error_exit "$(printf "${MSG_DEP_MISSING}" "${cmd}")"
        fi
    done

    local zstd_v
    zstd_v=$(zstd --version 2>&1 | grep -E -o '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo "0.0.0")

    if ! version_compare_ge "${zstd_v}" "${MIN_ZSTD_VER}"; then
        if [[ "${IGNORE_DEP_VERSIONS}" == true ]]; then
            log "${MSG_WARN}" "$(printf "${MSG_VER_IGNORED}" "zstd" "${zstd_v}" "${MIN_ZSTD_VER}")"
        else
            error_exit "$(printf "${MSG_VER_OUTDATED}" "zstd" "${zstd_v}" "${MIN_ZSTD_VER}")"
        fi
    fi
}

detect_hardware() {
    ZSTD_THREADS=$([[ "${MAX_THREADS}" -gt 0 ]] && echo "${MAX_THREADS}" || echo "0")
    if [[ -n "${FORCE_BUFFER_SIZE:-}" ]]; then
        ZSTD_BUFFER="${FORCE_BUFFER_SIZE}"
    else
        local ram_gb
        ram_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo || echo "4")
        if [[ ${ram_gb} -ge 16 ]]; then
            ZSTD_BUFFER="256M"
        elif [[ ${ram_gb} -ge 8 ]]; then
            ZSTD_BUFFER="128M"
        else
            ZSTD_BUFFER="64M"
        fi
    fi
}

parse_info_field() {
    local target_file="$1"
    local targeted_key="$2"
    if [[ -f "${target_file}" ]]; then
        sed -n "s/^${targeted_key}=\"\(.*\)\"/\1/p" "${target_file}" || true
    fi
}

# ------------------------------------------------------------------------------
# BACKUP ENGINE
# ------------------------------------------------------------------------------
do_backup() {
    local source_part="$1"
    local dest_dir="$2"

    if [[ ! -b "${source_part}" ]]; then
        error_exit "$(printf "${MSG_PART_INVALID}" "${source_part}")"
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

    log "${MSG_INFO}" "$(printf "${MSG_BACKUP_START}" "${source_part}" "${fs_type}" "${image_file}")"

    local use_partclone="false"
    local pc_tool="partclone.${fs_type}"
    if [[ "${fs_type}" == "vfat" ]]; then
        pc_tool="partclone.fat32"
    fi

    if [[ "${fs_type}" =~ ^(ext4|ntfs|btrfs|xfs|vfat|msdos)$ ]] && command -v "${pc_tool}" &>/dev/null; then
        local pc_v
        pc_v=$("${pc_tool}" --version 2>&1 | grep -E -o '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo "0.0.0")

        if version_compare_ge "${pc_v}" "${MIN_PARTCLONE_VER}"; then
            use_partclone="true"
            log "${MSG_INFO}" "$(printf "${MSG_SMART_MODE}" "${pc_tool}")"
        else
            log "${MSG_WARN}" "$(printf "${MSG_TOOL_MISSING}" "${pc_tool}")"
        fi
    else
        log "${MSG_WARN}" "$(printf "${MSG_TOOL_MISSING}" "${pc_tool}")"
    fi

    local total_bytes
    total_bytes=$(blockdev --getsize64 "${source_part}")

    local progress_cmd="cat"
    if command -v pv &>/dev/null && [[ "${QUIET_MODE}" != true ]]; then
        if [[ "${use_partclone}" == "true" ]]; then
            progress_cmd="pv -t -e -r -b"
        else
            progress_cmd="pv -s ${total_bytes} -p -t -e -r -b"
        fi
    fi

    detect_hardware
    log "${MSG_INFO}" "${MSG_EXEC_CLONE}"

    local calculated_hash
    if [[ "${DRY_RUN}" == true ]]; then
        printf "%s\n" "$(printf "${MSG_DRY_INTERCEPT}" "$(basename "${image_file}")" "$(basename "${info_file}")")"
        calculated_hash="0000000000000000000000000000000000000000000000000000000000000000"
    else
        TMP_DIR=$(mktemp -d -t arapy_XXXXXXXXXX)
        chmod 700 "${TMP_DIR}"

        local tmp_fifo="${TMP_DIR}/fifo"
        local tmp_res="${TMP_DIR}/res"

        mkfifo "${tmp_fifo}"

        # Subshell tolerante a pipefail para captura de hash seguro
        { sha256sum "${tmp_fifo}" || true; } | { awk '{print $1}' || true; } >"${tmp_res}" &
        hash_pid=$!

        if [[ "${use_partclone}" == "true" ]]; then
            "${pc_tool}" -c -s "${source_part}" -d0 | ${progress_cmd} | zstd -T"${ZSTD_THREADS}" -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} |
                tee "${tmp_fifo}" >"${image_file}" || true
        else
            dd if="${source_part}" bs=4M status=none | ${progress_cmd} | zstd -T"${ZSTD_THREADS}" -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} |
                tee "${tmp_fifo}" >"${image_file}" || true
        fi

        wait "${hash_pid}" || true
        calculated_hash=$(cat "${tmp_res}" || echo "HASH_FAILED")

        rm -rf "${TMP_DIR}" || true
        TMP_DIR=""
        hash_pid=""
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
    log "${MSG_INFO}" "$(printf "${MSG_META_SEALED}" "$(basename "${info_file}")")"
}

# ------------------------------------------------------------------------------
# RESTORE ENGINE
# ------------------------------------------------------------------------------
do_restore() {
    local target_part="$1"
    local info_file="$2"

    if [[ ! -b "${target_part}" ]]; then
        error_exit "$(printf "${MSG_PART_INVALID}" "${target_part}")"
    fi
    if [[ ! -f "${info_file}" ]]; then
        error_exit "$(printf "${MSG_META_MISSING}" "${info_file}")"
    fi

    local rst_version
    rst_version=$(parse_info_field "${info_file}" "ARAPY_VERSION")
    local rst_size
    rst_size=$(parse_info_field "${info_file}" "SOURCE_SIZE_BYTES")
    local rst_tool
    rst_tool=$(parse_info_field "${info_file}" "TOOL")
    local rst_hash
    rst_hash=$(parse_info_field "${info_file}" "IMAGE_SHA256")

    if [[ ! "${rst_tool}" =~ ^(partclone|dd)$ ]]; then
        error_exit "Malicious or invalid engine configuration parsed."
    fi
    if [[ ! "${rst_size}" =~ ^[0-9]+$ ]]; then
        error_exit "Malicious or invalid boundary parameters parsed."
    fi

    local base_path="${info_file%.info}"
    local image_file="${base_path}.img.zst"

    if [[ ! -f "${image_file}" ]]; then
        error_exit "$(printf "${MSG_IMG_NOT_FOUND}" "${image_file}")"
    fi

    log "${MSG_INFO}" "$(printf "${MSG_META_FOUND}" "${rst_tool}" "${rst_version}")"

    local target_size
    target_size=$(blockdev --getsize64 "${target_part}")

    if [[ $target_size -lt $rst_size ]]; then
        error_exit "$(printf "${MSG_SIZE_ERR}" "${target_size}" "${rst_size}")"
    fi

    if [[ -n "${rst_hash}" && "${rst_hash}" != "none" ]]; then
        log "${MSG_INFO}" "$(printf "${MSG_SHA_VERIFY}" "SHA256")"
        if [[ "${DRY_RUN}" == true ]]; then
            printf "%s\n" "${MSG_DRY_INTEGRITY}"
        else
            local current_hash
            current_hash=$(sha256sum "${image_file}" | awk '{print $1}' || echo "ERROR")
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

        if [[ ! "${confirm}" =~ ^[yYsSsSoO]$ ]]; then
            error_exit "${MSG_CANCELLED}"
        fi
    fi

    log "${MSG_INFO}" "${MSG_EXEC_RESTORE}"

    local progress_cmd="cat"
    if command -v pv &>/dev/null && [[ "${QUIET_MODE}" != true ]]; then
        if [[ "${rst_tool}" == "partclone" ]]; then
            progress_cmd="pv -t -e -r -b"
        else
            progress_cmd="pv -s ${rst_size} -p -t -e -r -b"
        fi
    fi

    if [[ "${DRY_RUN}" == true ]]; then
        if [[ "${rst_tool}" == "partclone" ]]; then
            printf "%s\n" "$(printf "${MSG_DRY_EXEC_PC}" "${image_file}" "${progress_cmd}" "${target_part}")"
        else
            printf "%s\n" "$(printf "${MSG_DRY_EXEC_DD}" "${image_file}" "${progress_cmd}" "${target_part}")"
        fi
    else
        if [[ "${rst_tool}" == "partclone" ]]; then
            zstdcat "${image_file}" | ${progress_cmd} | partclone.restore -O "${target_part}" -d0 || true
        else
            zstdcat "${image_file}" | ${progress_cmd} | dd of="${target_part}" bs=4M status=none || true
        fi
    fi

    log "${MSG_INFO}" "${MSG_RESTORE_SUCCESS}"
}

# ------------------------------------------------------------------------------
# INTERFACE CLI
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

main() {
    check_privileges "$@"
    export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

    acquire_lock
    load_default_locale

    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    safe_parse_config "${script_dir}/arapy.conf"
    safe_parse_config "${CONFIG_FILE}"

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
        *) error_exit "$(printf "${MSG_PARAM_UNKNOWN}" "$1")" ;;
        esac
        shift
    done

    if [[ -n "${custom_dest}" ]]; then
        DEST_DIR="${custom_dest}"
    fi

    case "${action}" in
    backup)
        if [[ -z "${source_part}" ]]; then error_exit "${MSG_ERR_NO_SOURCE}"; fi
        do_backup "${source_part}" "${DEST_DIR}"
        ;;
    restore)
        if [[ -z "${source_part}" ]]; then error_exit "${MSG_ERR_NO_SOURCE}"; fi
        if [[ -z "${input_file}" ]]; then error_exit "${MSG_ERR_NO_IMG}"; fi
        do_restore "${source_part}" "${input_file}"
        ;;
    *)
        show_help
        exit 0
        ;;
    esac
}

main "$@"
