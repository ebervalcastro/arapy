#!/usr/bin/env bash
# ==============================================================================
# 01_SETUP_ENV.SH - Criação e Formatação de Partições Virtuais no Workspace
# ==============================================================================
set -e

# Define o workspace relativo à pasta de testes onde o script está
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_DIR="${SCRIPT_DIR}/workspace"
DISKS_DIR="${TEST_DIR}/disks"
MNT_DIR="${TEST_DIR}/mnt"
BACKUP_DIR="${TEST_DIR}/backups"

echo "=== [1/3] Iniciando Preparação do Ambiente de Testes ==="

# --- VALIDAÇÃO DE ESPAÇO EM DISCO ---
mkdir -p "$TEST_DIR"
ESPACONECESSARIO=18874368 # 18 GB em KB
ESPACODISPONIVEL=$(df -k "$TEST_DIR" | awk 'NR==2 {print $4}')

if [ "$ESPACODISPONIVEL" -lt "$ESPACONECESSARIO" ]; then
    echo -e "\n\e[31m[-] FALHA CRÍTICA: Espaço insuficiente em disco!\e[0m"
    echo "Espaço disponível: $((ESPACODISPONIVEL / 1024 / 1024)) GB"
    echo "Espaço necessário: 18 GB"
    echo "Abortando para evitar travamentos no sistema."
    exit 1
fi
# -------------------------------------

mkdir -p "$DISKS_DIR" "$MNT_DIR" "$BACKUP_DIR"
FS_TYPES=("ext4" "vfat" "xfs" "ntfs")

for fs in "${FS_TYPES[@]}"; do
    echo -e "\n[*] Criando disco virtual de 2GB para: $fs"
    img_path="${DISKS_DIR}/disk_${fs}.img"

    # Cria o arquivo de imagem esparso
    dd if=/dev/zero of="$img_path" bs=1M count=0 seek=2048 status=none

    # Associa temporariamente a um loop device
    loop_dev=$(sudo losetup -f --show "$img_path")
    echo "    Associado a $loop_dev"

    echo "    Formatando em $fs..."
    case "$fs" in
        ext4)  sudo mkfs.ext4 -F "$loop_dev" > /dev/null 2>&1 ;;
        vfat)  sudo mkfs.vfat -F 32 "$loop_dev" > /dev/null 2>&1 ;;
        xfs)   sudo mkfs.xfs -f "$loop_dev" > /dev/null 2>&1 ;;
        ntfs)  sudo mkfs.ntfs -Q -F "$loop_dev" > /dev/null 2>&1 ;;
    esac

    # Monta para popular dados
    mount_point="${MNT_DIR}/${fs}"
    mkdir -p "$mount_point"
    sudo mount "$loop_dev" "$mount_point"

    echo "    Gerando dados simulados (150MB)..."
    sudo dd if=/dev/urandom of="${mount_point}/dados_aleatorios.bin" bs=1M count=150 status=none
    sudo echo "Arapy Test File para formato $fs" | sudo tee "${mount_point}/readme.txt" > /dev/null

    # Limpa montagem e loop
    sudo umount "$mount_point"
    sudo losetup -d "$loop_dev"
done

echo -e "\n\e[32m=== Ambiente preparado com sucesso em: $TEST_DIR ===\e[0m"
