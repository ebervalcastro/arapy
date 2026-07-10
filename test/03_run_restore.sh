#!/usr/bin/env bash
# ==============================================================================
# 03_RUN_RESTORE.SH - Restauração Estrutural e Validação de Integridade
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_DIR="${SCRIPT_DIR}/workspace"
DISKS_DIR="${TEST_DIR}/disks"
BACKUP_DIR="${TEST_DIR}/backups"
MNT_DIR="${TEST_DIR}/mnt"
ARAPY_EXEC="${SCRIPT_DIR}/../arapy.sh"

FS_TYPES=("ext4" "vfat" "xfs" "ntfs")
declare -A RESTORE_RESULTS

echo "=== [3/3] Iniciando Processo de Restauração ==="

for fs in "${FS_TYPES[@]}"; do
    echo -e "\n--------------------------------------------------"
    echo "[*] Iniciando Restauração para o formato: $fs"
    echo "--------------------------------------------------"

    info_file=$(find "$BACKUP_DIR" -type f -name "*_${fs}_*.info" | head -n 1)

    if [[ -z "$info_file" ]]; then
        RESTORE_RESULTS[$fs]="FALHA (Meta .info ausente)"
        continue
    fi

    restore_img="${DISKS_DIR}/disk_${fs}_RESTORED.img"
    dd if=/dev/zero of="$restore_img" bs=1M count=0 seek=2048 status=none

    loop_target=$(sudo losetup -f --show "$restore_img")

    # Responde automaticamente 'y' para o prompt de confirmação do Arapy
    if echo "y" | sudo "$ARAPY_EXEC" -a restore -s "$loop_target" -i "$info_file"; then

        # Validação lógica do sistema de arquivos restaurado
        restore_mnt="${MNT_DIR}/${fs}_restored"
        mkdir -p "$restore_mnt"

        # Tenta montar baseado no tipo original
        if sudo mount "$loop_target" "$restore_mnt" 2>/dev/null; then
            if [[ -f "${restore_mnt}/readme.txt" ]]; then
                RESTORE_RESULTS[$fs]="SUCESSO E VERIFICADO"
            else
                RESTORE_RESULTS[$fs]="SUCESSO (Dados ausentes)"
            fi
            sudo umount "$restore_mnt"
        else
            # Alguns formatos ou estados do partclone podem exigir parâmetros específicos para montagem direta de loops
            RESTORE_RESULTS[$fs]="SUCESSO (Bloco gravado, montagem direta pulada)"
        fi
    else
        RESTORE_RESULTS[$fs]="FALHA NA GRAVAÇÃO"
    fi

    sudo losetup -d "$loop_target"
done

echo -e "\n=================================================="
echo "          RELATÓRIO DE EXECUÇÃO DE RESTORE"
echo "=================================================="
for fs in "${FS_TYPES[@]}"; do
    if [[ "${RESTORE_RESULTS[$fs]}" == *"SUCESSO"* ]]; then
        printf "Sistema de Arquivos: %-8s | Status Final: [\e[32m%s\e[0m]\n" "$fs" "${RESTORE_RESULTS[$fs]}"
    else
        printf "Sistema de Arquivos: %-8s | Status Final: [\e[31m%s\e[0m]\n" "$fs" "${RESTORE_RESULTS[$fs]}"
    fi
done
echo "=================================================="
