# ARAPY

Arapy is a high-performance, stream-oriented partition backup and restoration engine designed to safeguard disk architectures with maximum I/O efficiency. Operating via a sidecar dual-file system, it separates large data streams from metadata, allowing instantaneous configuration reads and native validation. To maximize storage device lifespans and avoid heavy disk write operations, it creates an on-the-fly virtual RAM pipe to fork cryptographic checksumming concurrently while executing data compression.

Arapy features intelligent partclone block allocation alongside low-level bit-to-bit fallback handlers, full execution simulation capabilities, dynamic hardware-adaptive tuning, and resilient multilingual native environment switching.

Whether you are performing routine server backups, cloning NVMe SSDs, or executing disaster recovery procedures, Arapy dynamically adapts to your hardware to deliver maximum performance.

## Key Features

* Smart Cloning: Uses partclone to copy only the blocks currently in use (supports ext4, ntfs, btrfs, xfs, fat32, etc.), drastically reducing backup size and time.
* Automatic Fallback: If a file system is unrecognized or unsupported by partclone, the script automatically falls back to a highly reliable dd bit-to-bit copy.
* Hardware Optimized: Dynamically detects available system RAM and adjusts zstd compression threads and I/O buffer sizes (up to 256MB) to eliminate bottlenecks on fast NVMe drives. Max threads and buffer sizes can also be hardcoded via configurations.
* Dual-File Sidecar Architecture: Separate the heavy compressed image (.img.zst) from its tiny metadata descriptor (.info), simplifying storage management.
* Zero-Double-Writing Pipeline: Utilizes a virtual RAM Named Pipe (FIFO) to compute the cryptographic SHA256 integrity hash on-the-fly during compression, ensuring the block stream is written exactly once to protect SSD lifespan (TBW).
* Advanced Telemetry & Safety Guards: Tracks script versioning, nominal partition geometry, exact compressed stream byte sizes, and embedded SHA256 checksums inside the descriptor file to abort restore tasks instantly if partition size bounds or verification hashes fail.
* Dual Execution Modes: Operates either as a system-wide global utility or as a 100% portable local script from adjacent directories (ideal for Live USB rescue environments).
* Simulation Mode (Dry-Run): Includes a non-destructive testing flag to validate system architecture, disk parameters, remote mounts, and hardware tuning without writing any data.
* Multilingual (i18n & l10n): Native support for 25 languages.

## Prerequisites and Dependencies

Arapy categorizes its dependencies to ensure system stability while allowing deployment in minimal rescue environments.

### Mandatory Core Dependencies
These tools are explicitly checked at runtime. The architecture will gracefully abort if any of these components are missing:
* `zstd` (v1.4.0+)
* `partclone` (v0.3.0+)
* `util-linux` (v2.30+)
* `coreutils` (v8.25+)
* `awk` / `gawk` (v4.0+)
* `sed` (v4.2+)

### Optional Enhancement Dependencies
These utilities are automatically detected. If present, they unlock advanced engine capabilities:
* `pv`

### Package Installation (Tipical)

#### On Debian/Ubuntu-based systems:

sudo apt update
sudo apt install partclone zstd util-linux coreutils awk sed pv

#### On Fedora-based systems:
sudo dnf install partclone zstd util-linux coreutils gawk sed pv

#### On Arch Linux-based systems:
sudo pacman -Syu
sudo pacman -S partclone zstd util-linux coreutils awk sed pv

## Installation & Portability

### Option 1: Portable / Local Mode (Recommended for Rescue USBs)

No installation required. Extract Arapy into any folder or external drive. The script will automatically prioritize an adjacent `arapy.conf` and local `locales/` directory over system-wide paths.

cd arapy_directory
sudo ./arapy.sh [OPTIONS]

### Option 2: Global System Deployment

To deploy Arapy system-wide with centralized configurations:

1. Create the system directories:
   `sudo mkdir -p /etc/arapy/locales`
   
2. Install the executable, configuration, and locales:
   `sudo cp arapy.sh /usr/local/bin/arapy`
   `sudo chmod +x /usr/local/bin/arapy`
   `sudo cp arapy.conf /etc/arapy/`
   `sudo cp locales/* /etc/arapy/locales/`

## Configuration

The runtime configuration is loaded from the adjacent directory in portable mode, falling back to `/etc/arapy/arapy.conf`. You can edit this file to set defaults:

### Default directory where backup structures will be saved.
DEST_DIR="/mnt/data/system_backups"

### ZSTD utility compression level (Valid values: 1 to 19).
COMPRESS_LEVEL=3

### Force or limit CPU threads for ZSTD compression (0 = Auto/All cores)
MAX_THREADS=0

### Override dynamic RAM detection and force standard I/O block size (e.g., 128M)
FORCE_BUFFER_SIZE=""

### Safety Automation Flags
AUTO_UMOUNT=false
QUIET_MODE=false
CHECKSUM_VERIFY=true
PRE_RESTORE_CHECK=true

### Interface Language (e.g., "en", "pt_BR", "es", "ja", "ru", "pt_PT").

#### Leave empty ("") to automatically detect based on the system's $LANG variable.
UI_LANG=""

## Usage

Arapy must be run with root privileges.

### View Help Menu
arapy --help

### Non-Destructive Testing (Dry-Run Simulation)
To validate the architecture, configuration parameters, and storage state without writing data or creating real backup blocks, add the `-t` or `--test` flag to any action:
`sudo arapy -a backup -s /dev/nvme0n1p3 --test`
`sudo arapy -a restore -s /dev/nvme0n1p3 -i /tmp/backups/arapy-backup_ntfs_timestamp.info --test`

### Performing a Backup
To back up a partition, use the -a backup flag and specify the source partition with -s. You can optionally specify a destination folder with -d (overriding the .conf file).
sudo arapy -a backup -s /dev/nvme0n1p3
sudo arapy -a backup -s /dev/sda1 -d /mnt/external_drive/backups

### Performing a Restore
To restore a partition, use the -a restore flag, specify the target partition with -s, and point strictly to the metadata descriptor .info file with -i.
sudo arapy -a restore -s /dev/nvme0n1p3 -i /mnt/backups/arapy-backup_ntfs_timestamp.info

## Supported Languages

Arapy ships with full localization for the following 25 languages/regions:
* English (US & UK)
* Portuguese (Brazil & Portugal)
* Spanish, French, Italian, German, Dutch, Polish, Czech, Ukrainian, Russian
* Mandarin, Japanese, Korean, Hindi, Bengali, Vietnamese, Thai, Indonesian
* Arabic, Hebrew
* Turkish

## License

This project is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation; either version 3 of the License, or (at your option) any later version.

***

Disclaimer: Disk cloning and partition restoration are high-risk operations. Always double-check your target partition (-s) before confirming a restore operation. The authors are not responsible for accidental data loss.
