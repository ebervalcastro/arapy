#!/usr/bin/env bash

# ==============================================================================
# ARAPY - High-Performance Partition Backup and Restore Tool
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

set -e
set -o pipefail

ARAPY_VERSION="1.0.0"

# --- CORE PATHWAY DEFAULTS ---
CONFIG_FILE="/etc/arapy/arapy.conf"
DEST_DIR="/tmp/backups"
LOG_FILE="/var/log/arapy.log"
FILENAME_PREFIX="arapy-backup"
DATE_FORMAT="%Y%m%d_%H%M%S"

# --- RUNTIME OPTIMIZATION PROPERTIES ---
COMPRESS_LEVEL=3
MAX_THREADS=0
FORCE_BUFFER_SIZE=""
QUIET_MODE=false
DRY_RUN=false

# ------------------------------------------------------------------------------
# DEFAULT LOCALE MATRIX
# ------------------------------------------------------------------------------
load_default_locale() {
    MSG_INFO="INFO"
    MSG_ERR="ERROR"
    MSG_WARN="WARNING"
    MSG_REQ_ROOT="[*] Elevated privileges required. Re-executing with sudo..."
    MSG_DEP_MISSING="Essential dependency missing: %s"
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

# ------------------------------------------------------------------------------
# AUDIT LOGGING MODULE
# ------------------------------------------------------------------------------
log() {
    local type="$1"
    local message="[$type] $2"

    # Print to standard output unless explicit quiet execution is requested
    if [[ "$QUIET_MODE" != true ]]; then
        printf "%s\n" "${message}"
    fi

    # Record logs persistently to file, handling nested directory creation
    if [[ -n "$LOG_FILE" ]]; then
        mkdir -p "$(dirname "$LOG_FILE")"
        printf "%s %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "${message}" >> "$LOG_FILE"
    fi
}

error_exit() {
    log "$MSG_ERR" "$1"
    exit 1
}

# ------------------------------------------------------------------------------
# ENVIRONMENT HARDENING & LOCALIZATION
# ------------------------------------------------------------------------------
check_privileges() {
    # Ensure immediate elevation. Re-invoking prevents context switching midway.
    if [[ "${EUID}" -ne 0 ]]; then
        printf "%s\n" "${MSG_REQ_ROOT}"
        exec sudo "$0" "$@"
    fi
}

load_localization() {
    load_default_locale
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    # Dynamically inject language files from custom properties or configurations
    if [[ -n "$UI_LANG" ]]; then
        if [[ -f "${script_dir}/${UI_LANG}.sh" ]]; then
            source "${script_dir}/${UI_LANG}.sh"
        elif [[ -f "${UI_LANG}" ]]; then
            source "${UI_LANG}"
        fi
    fi
}

check_dependencies() {
    # Scan environment for binary prerequisites before opening pipes
    local deps=("zstd" "blkid" "blockdev" "sha256sum" "tee" "mkfifo" "awk")
    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            local err_msg
            printf -v err_msg "$MSG_DEP_MISSING" "$cmd"
            error_exit "$err_msg"
        fi
    done
}

detect_hardware() {
    # Configure multithread capabilities based on flag overrides or all available cores
    if [[ "$MAX_THREADS" -gt 0 ]]; then
        ZSTD_THREADS="$MAX_THREADS"
    else
        ZSTD_THREADS="0"
    fi

    # Scale allocation chunk structures proportionately to total active system memory
    if [[ -n "$FORCE_BUFFER_SIZE" ]]; then
        ZSTD_BUFFER="$FORCE_BUFFER_SIZE"
    else
        local ram_kb=$(grep MemTotal /proc/meminfo | awk '{print $2}')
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
# BACKUP ENGINE (UNIVERSAL CRYPTOGRAPHIC NAMED PIPE STREAM)
# ------------------------------------------------------------------------------
do_backup() {
    local source_part="$1"
    local dest_dir="$2"

    # Enforce device node constraints
    if [[ ! -b "$source_part" ]]; then
        local err_part; printf -v err_part "$MSG_PART_INVALID" "$source_part"
        error_exit "$err_part"
    fi
    mkdir -p "$dest_dir"

    local fs_type=$(blkid -s TYPE -o value "$source_part" || echo "unknown")
    local timestamp=$(date +"$DATE_FORMAT")

    # Define twin sidecar output files
    local base_path="${dest_dir}/${FILENAME_PREFIX}_${fs_type}_${timestamp}"
    local image_file="${base_path}.img.zst"
    local info_file="${base_path}.info"

    local start_msg; printf -v start_msg "$MSG_BACKUP_START" "$source_part" "$fs_type" "$image_file"
    log "$MSG_INFO" "${start_msg}"

    # Determine intelligent partclone utilities mapping based on target filesystem
    local use_partclone="false"
    local pc_tool="partclone.$fs_type"
    [[ "$fs_type" == "vfat" ]] && pc_tool="partclone.fat32"

    if command -v "$pc_tool" &> /dev/null; then
        use_partclone="true"
        local smart_msg; printf -v smart_msg "$MSG_SMART_MODE" "$pc_tool"
        log "$MSG_INFO" "${smart_msg}"
    else
        local tool_warn; printf -v tool_warn "$MSG_TOOL_MISSING" "$pc_tool"
        log "$MSG_WARN" "${tool_warn}"
    fi

    local total_bytes=$(blockdev --getsize64 "$source_part")

    # Inject real-time progress monitor if available and not explicitly suppressed
    local progress_cmd="cat"
    if command -v pv &> /dev/null && [[ "$QUIET_MODE" != true ]]; then
        progress_cmd="pv -s $total_bytes -p -t -e -r -b"
    fi

    detect_hardware
    log "$MSG_INFO" "${MSG_EXEC_CLONE}"

    local calculated_hash
    if [[ "$DRY_RUN" == true ]]; then
        local dry_bk; printf -v dry_bk "$MSG_DRY_INTERCEPT" "$(basename "$image_file")" "$(basename "$info_file")"
        printf "%s\n" "${dry_bk}"
        calculated_hash="0000000000000000000000000000000000000000000000000000000000000000"
    else
        # RAM PIPELINE: Creates virtual pipe to calculate hash simultaneously during compression.
        # This completely avoids post-backup file reads and eliminates double writing on SSD nodes.
        local hash_pipe="/tmp/arapy_hash_$$"
        local res_tmp="/tmp/arapy_res_$$"
        rm -f "$hash_pipe" "$res_tmp"
        mkfifo "$hash_pipe"

        # Fork hash sifting thread to catch stream asynchronously
        sha256sum "$hash_pipe" | awk '{print $1}' > "$res_tmp" &
        local hash_pid=$!

        # Universal single-pass execution stream pipeline
        if [[ "$use_partclone" == "true" ]]; then
            "$pc_tool" -c -s "$source_part" -d0 | $progress_cmd | zstd -T${ZSTD_THREADS} -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} | \
                tee "$hash_pipe" > "$image_file"
        else
            dd if="$source_part" bs=4M status=none | $progress_cmd | zstd -T${ZSTD_THREADS} -B${ZSTD_BUFFER} -${COMPRESS_LEVEL} | \
                tee "$hash_pipe" > "$image_file"
        fi

        # Synchronize background process threads and harvest data
        wait $hash_pid
        calculated_hash=$(cat "$res_tmp")
        rm -f "$hash_pipe" "$res_tmp"
    fi

    # Package uncompressed declarative metadata container file
    cat <<EOF > "$info_file"
ARAPY_VERSION="$ARAPY_VERSION"
SOURCE="$source_part"
FSTYPE="$fs_type"
SOURCE_SIZE_BYTES=$total_bytes
TOOL="$([[ "$use_partclone" == "true" ]] && echo "partclone" || echo "dd")"
DATE="$timestamp"
IMAGE_SHA256="$calculated_hash"
EOF

    log "$MSG_INFO" "${MSG_BACKUP_SUCCESS}"
    local seal_msg; printf -v seal_msg "$MSG_META_SEALED" "$(basename "$info_file")"
    log "$MSG_INFO" "${seal_msg}"
}

# ------------------------------------------------------------------------------
# RESTORE ENGINE (RESTORATION BLOCK INJECTION ENGINE)
# ------------------------------------------------------------------------------
do_restore() {
    local target_part="$1"
    local info_file="$2"

    if [[ ! -b "$target_part" ]]; then
        local err_t_part; printf -v err_t_part "$MSG_PART_INVALID" "$target_part"
        error_exit "$err_t_part"
    fi

    if [[ ! -f "$info_file" ]]; then
        local err_m_miss; printf -v err_m_miss "$MSG_META_MISSING" "$info_file"
        error_exit "$err_m_miss"
    fi

    # Absorb sidecar parameters directly into execution memory
    source "$info_file"

    local base_path="${info_file%.info}"
    local image_file="${base_path}.img.zst"

    if [[ ! -f "$image_file" ]]; then
        local no_img_err; printf -v no_img_err "$MSG_IMG_NOT_FOUND" "$image_file"
        error_exit "$no_img_err"
    fi

    local meta_msg; printf -v meta_msg "$MSG_META_FOUND" "$TOOL" "$ARAPY_VERSION"
    log "$MSG_INFO" "${meta_msg}"

    # Geometrical safety gate - Protects layout from boundary truncation errors
    local target_size=$(blockdev --getsize64 "$target_part")
    if [[ "$target_size" -lt "$SOURCE_SIZE_BYTES" ]]; then
        local size_err; printf -v size_err "$MSG_SIZE_ERR" "$target_size" "$SOURCE_SIZE_BYTES"
        error_exit "$size_err"
    fi

    # Read image content directly to calculate and compare verification hashes in a single read
    if [[ -n "$IMAGE_SHA256" && "$IMAGE_SHA256" != "none" ]]; then
        local verify_msg; printf -v verify_msg "$MSG_SHA_VERIFY" "SHA256"
        log "$MSG_INFO" "${verify_msg}"

        if [[ "$DRY_RUN" == true ]]; then
            printf "%s\n" "${MSG_DRY_INTEGRITY}"
        else
            local current_hash=$(sha256sum "$image_file" | awk '{print $1}')
            if [[ "$current_hash" != "$IMAGE_SHA256" ]]; then
                error_exit "$MSG_SHA_FAIL"
            fi
            log "$MSG_INFO" "${MSG_SHA_PASS}"
        fi
    fi

    # Prompt user with safety confirmation check to avoid accidental formatting disasters
    if [[ "$QUIET_MODE" != true ]]; then
        printf "%s\n" "${MSG_RESTORE_WARN_1}"
        printf "${MSG_RESTORE_WARN_2}\n" "$target_part"
        printf "${MSG_RESTORE_WARN_3}\n" "$(basename "$image_file")"
        printf "%s\n" "${MSG_RESTORE_WARN_1}"

        if [[ "$DRY_RUN" == true ]]; then
            printf "%s\n" "${MSG_DRY_PROMPT}"
            confirm="y"
        else
            read -p "$MSG_RESTORE_PROMPT" confirm
        fi
        [[ "$confirm" =~ ^[yYsSsSoO]$ ]] || error_exit "$MSG_CANCELLED"
    fi

    log "$MSG_INFO" "${MSG_EXEC_RESTORE}"

    local progress_cmd="cat"
    if command -v pv &> /dev/null && [[ "$QUIET_MODE" != true ]]; then
        progress_cmd="pv -s $SOURCE_SIZE_BYTES -p -t -e -r -b"
    fi

    # Final execution path modeling switcher
    if [[ "$DRY_RUN" == true ]]; then
        if [[ "$TOOL" == "partclone" ]]; then
            local dry_pc; printf -v dry_pc "$MSG_DRY_EXEC_PC" "$image_file" "$progress_cmd" "$target_part"
            printf "%s\n" "${dry_pc}"
        else
            local dry_dd; printf -v dry_dd "$MSG_DRY_EXEC_DD" "$image_file" "$progress_cmd" "$target_part"
            printf "%s\n" "${dry_dd}"
        fi
    else
        if [[ "$TOOL" == "partclone" ]]; then
            zstdcat "$image_file" | partclone.restore -O "$target_part" -d0
        else
            zstdcat "$image_file" | dd of="$target_part" bs=4M status=none
        fi
    fi

    log "$MSG_INFO" "${MSG_RESTORE_SUCCESS}"
}

# ------------------------------------------------------------------------------
# DISPLAY HELPER INTERFACE MODULE
# ------------------------------------------------------------------------------
show_help() {
    printf "%s\n" "${MSG_RESTORE_WARN_1}"
    printf "%s\n" "${MSG_HELP_HEADER}"
    printf "%s\n" "${MSG_RESTORE_WARN_1}"
    printf "${MSG_HELP_USAGE}\n\n" "$0"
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
    # Check execution privileges immediately to lock the operational environment context
    check_privileges "$@"

    # Initialize default runtime localization tables
    load_default_locale

    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    # Absorb configuration maps from portable local scopes or system locations
    if [[ -f "${script_dir}/arapy.conf" ]]; then source "${script_dir}/arapy.conf"; fi
    if [[ -f "$CONFIG_FILE" ]]; then source "$CONFIG_FILE"; fi

    # Apply properties defined inside individual active locale configuration scripts
    load_localization

    # Verify underlying system binaries before parsing switches
    check_dependencies

    local action="" source_part="" custom_dest="" input_file=""

    # Structural parameter processing loop
    while [[ "$#" -gt 0 ]]; do
        case $1 in
            -a|--action) action="$2"; shift ;;
            -s|--source) source_part="$2"; shift ;;
            -d|--dest)   custom_dest="$2"; shift ;;
            -i|--image)  input_file="$2"; shift ;;
            -t|--test)   DRY_RUN=true ;;
            -h|--help)   show_help; exit 0 ;;
            *)
                local illegal_err; printf -v illegal_err "$MSG_PARAM_UNKNOWN" "$1"
                error_exit "$illegal_err"
                ;;
        esac
        shift
    done

    [[ -n "$custom_dest" ]] && DEST_DIR="$custom_dest"

    # Execution route evaluation matrix
    case "$action" in
        backup)
            [[ -z "$source_part" ]] && error_exit "${MSG_ERR_NO_SOURCE}"
            do_backup "$source_part" "$DEST_DIR"
            ;;
        restore)
            [[ -z "$source_part" ]] && error_exit "${MSG_ERR_NO_SOURCE}"
            [[ -z "$input_file" ]] && error_exit "${MSG_ERR_NO_IMG}"
            do_restore "$source_part" "$input_file"
            ;;
        *)
            show_help
            exit 0
            ;;
    esac
}

main "$@"
