# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0] - 2026-07-10

This is the initial official stable release of **Arapy**, marking its readiness for production deployment environments. It consolidates a high-performance, stream-oriented architecture designed for safe and efficient partition backup and disaster recovery.

### Added
*   **Dual-File Sidecar Architecture:** Implemented a clean separation of concerns by splitting backups into a compressed binary data block (`.img.zst`) and a lightweight, human-readable metadata descriptor (`.info`), removing the structural overhead of legacy container formats.
*   **Intelligent Block Cloning:** Native integration with `partclone` engines to copy exclusively allocated file system blocks (supporting Ext4, NTFS, Btrfs, XFS, and FAT32), drastically reducing backup image footprints and operations time.
*   **Bit-to-Bit Fallback Engine:** Robust low-level fallback path utilizing raw `dd` byte streaming to capture unsupported, unmapped, or corrupted file system tables safely.
*   **Asynchronous RAM Hashing Pipeline:** Integrated virtual RAM Named Pipes (`mkfifo`) and background forking threads to calculate cryptographic SHA256 validation hashes on-the-fly while executing data compression, preventing post-backup I/O read loops.
*   **Comprehensive Simulation Engine (Dry-Run):** Non-destructive validation subsystem via `-t` or `--test` flags to map target boundaries, check system geometry, trace remote configurations, and preview exact pipeline execution blocks without modifying disk states.
*   **Dynamic Localization System (i18n):** Native support for 25 languages and regional variations, governed by a rigid English backplane mechanism that automatically adapts to the user shell environment context.
*   **Portable and System Deployment Modes:** Support for standalone execution from live USB recovery contexts or centralized global integration with custom system overrides via `/etc/arapy/arapy.conf`.
*   **Static Analysis Test Suite:** Implemented a local `run_tests.sh` automation script leveraging `shellcheck` and `shfmt` to guarantee architectural code quality, POSIX compliance, and error-free pipeline syntax before production releases.

### Performance
*   **Hardware-Adaptive Resource Tuning:** Automatic micro-benchmarking of physical memory constraints during boot to dynamically scale `zstd` compression thread allocation arrays and I/O cluster buffers (ranging up to 256MB) to eliminate fast NVMe drive structural bus bottlenecks.

### Security
*   **Geometrical Boundary Safety Gates:** Hard-coded validation logic that intercepts restoration streams and evaluates physical sector capacities before opening disk buses, blocking actions instantly if target sectors cannot accommodate the original source constraints.
*   **Cryptographic Stream Validation:** Automated single-read checksum validation routines running direct hashes on restoration target blocks, aborting deployment sequences if data blocks show external tampering or corruption.
*   **Destructive Execution Prompts:** Multi-layered CLI visualization panels and interactive verification gates designed to suppress accidental over-writing loops on raw block devices during live rescue routines.
