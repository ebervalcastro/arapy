#!/usr/bin/env bash
# ==============================================================================
# 02_RUN_BACKUP.SH - Automação e Relatório do Motor de Backup (Raiz)
# ==============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_DIR="${SCRIPT_DIR}/workspace"
DISKS_DIR="${TEST_DIR}/disks"
BACKUP_DIR="${TEST_DIR}/backups"
ARAPY_EXEC="${SCRIPT_DIR}/../arapy.sh" # Aponta corretamente para a raiz do projeto

if [[ ! -f "$ARAPY_EXEC" ]]; then
    echo -e "\e[31m[-] Erro: O executável $ARAPY_EXEC não foi encontrado!\e[0m"
    exit 1
fi

chmod +x "$ARAPY_EXEC"
FS_TYPES=("ext4" "vfat" "xfs" "ntfs")
declare -A BACKUP_RESULTS

echo "=== [2/3] Iniciando Execução dos Backups ==="

for fs in "${FS_TYPES[@]}"; do
    echo -e "\n--------------------------------------------------"
    echo "[*] Processando Backup para o formato: $fs"
    echo "--------------------------------------------------"

    img_path="${DISKS_DIR}/disk_${fs}.img"
    if [[ ! -f "$img_path" ]]; then
        BACKUP_RESULTS[$fs]="FALHA (Imagem de origem não encontrada)"
        continue
    fi

    # Associa ao loop device em modo bloco
    sudo losetup -D 2>/dev/null || true
    loop_dev=$(sudo losetup -f --show "$img_path")

    # Executa o Arapy
    set +e
    sudo "$ARAPY_EXEC" -a backup -s "$loop_dev" -d "$BACKUP_DIR"
    arapy_status=$?
    set -e

    if [[ $arapy_status -eq 0 || $arapy_status -eq 141 ]]; then
        BACKUP_RESULTS[$fs]="SUCESSO"
    else
        BACKUP_RESULTS[$fs]="FALHA (Código: $arapy_status)"
    fi

    sudo losetup -d "$loop_dev"
done

echo -e "\n=================================================="
echo "          RELATÓRIO DE EXECUÇÃO DE BACKUP"
echo "=================================================="
for fs in "${FS_TYPES[@]}"; do
    if [[ "${BACKUP_RESULTS[$fs]}" == "SUCESSO" ]]; then
        printf "Sistema de Arquivos: %-8s | Status: [\e[32m%s\e[0m]\n" "$fs" "${BACKUP_RESULTS[$fs]}"
    else
        printf "Sistema de Arquivos: %-8s | Status: [\e[31m%s\e[0m]\n" "$fs" "${BACKUP_RESULTS[$fs]}"
    fi
done
echo "=================================================="
