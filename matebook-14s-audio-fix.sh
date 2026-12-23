#!/bin/bash
set -euo pipefail

# ==============================================================================
# Huawei MateBook 14s (HKD-WXX / Conexant CX11880) Event-Driven Audio Fix
# Risolve: altoparlanti muti, bilanciere volume bloccato, switch jack 3.5mm
#          e rumore bianco ciclico durante le pause (zero polling loop).
# ==============================================================================

SERVICE_NAME="huawei-soundcard-headphones-monitor"
BIN_PATH="/usr/local/bin/${SERVICE_NAME}.sh"
UNIT_PATH="/etc/systemd/system/${SERVICE_NAME}.service"
MODPROBE_PATH="/etc/modprobe.d/huawei-matebook-audio-fix.conf"

if [ "$(id -u)" -ne 0 ]; then
    echo "Errore: esegui lo script come root (es. sudo bash $0)" >&2
    exit 1
fi

# --- Modalità Disinstallazione ---
if [ "${1:-}" = "--uninstall" ]; then
    echo "Rimozione di ${SERVICE_NAME}..."
    systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
    rm -f "${BIN_PATH}" "${UNIT_PATH}" "${MODPROBE_PATH}"
    systemctl daemon-reload
    echo "Disinstallazione completata. Riavvia il PC per ripristinare i default."
    exit 0
fi

# --- 1. Controllo di sicurezza hardware ---
if ! grep -h '^Codec:' /proc/asound/card*/codec#* 2>/dev/null | grep -qF 'Conexant CX11880'; then
    echo "Errore: chip audio 'Conexant CX11880' non rilevato su questo PC." >&2
    echo "Installazione annullata per sicurezza." >&2
    exit 1
fi

# --- 2. Installazione dipendenze (Debian / Ubuntu / Linux Mint) ---
if command -v apt-get >/dev/null 2>&1; then
    echo "[1/4] Verifica e installazione di alsa-tools e alsa-utils..."
    apt-get update -qq
    apt-get install -y -qq alsa-tools alsa-utils
else
    for cmd in hda-verb amixer pactl; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            echo "Errore: comando '$cmd' mancante. Installa alsa-tools, alsa-utils e pulseaudio-utils." >&2
            exit 1
        fi
    done
fi

# --- 3. Disabilita il risparmio energetico del codec HDA ---
echo "[2/4] Configurazione power_save=0 per evitare reset e click audio..."
cat <<'EOF' > "${MODPROBE_PATH}"
# Evita lo spegnimento del chip Conexant CX11880 che cancella il routing HDA
options snd_hda_intel power_save=0
EOF
echo 0 > /sys/module/snd_hda_intel/parameters/power_save 2>/dev/null || true

# --- 4. Creazione del demone guidato dagli eventi ---
echo "[3/4] Installazione script di monitoraggio in ${BIN_PATH}..."
cat <<'EOF' > "${BIN_PATH}"
#!/bin/bash

while true; do
    idx=$(grep -m1 'sof-hda-dsp' /proc/asound/cards 2>/dev/null | grep -Eo '^\s*[0-9]+' | tr -d ' ')
    if [ -z "${idx}" ]; then
        sleep 2
        continue
    fi

    HDA_DEVICE="/dev/snd/hwC${idx}D0"

    # Cerca la prima sessione utente grafica attiva con PipeWire/PulseAudio pronto
    ACTIVE_UID=""
    ACTIVE_USER=""
    for runtime_dir in /run/user/*; do
        uid="${runtime_dir##*/}"
        if [[ "$uid" =~ ^[0-9]+$ ]] && [ "$uid" -ge 1000 ]; then
            user=$(id -un "$uid" 2>/dev/null || true)
            if [ -n "$user" ] && runuser -u "$user" -- env XDG_RUNTIME_DIR="$runtime_dir" pactl info >/dev/null 2>&1; then
                ACTIVE_UID="$uid"
                ACTIVE_USER="$user"
                break
            fi
        fi
    done

    if [ -z "$ACTIVE_USER" ]; then
        sleep 2
        continue
    fi

    sleep 3

    apply_fix() {
        if amixer -c"${idx}" get Headphone 2>/dev/null | grep -q "\[off\]"; then
            # Cuffie scollegate -> Altoparlanti interni
            hda-verb "${HDA_DEVICE}" 0x16 0x701 0x0001 >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x17 0x70C 0x0002 >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x1  0x715 0x2    >/dev/null 2>&1 || true
        else
            # Cuffie collegate -> Jack 3.5 mm
            hda-verb "${HDA_DEVICE}" 0x16 0x701 0x0000 >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x17 0x70C 0x0000 >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x1  0x717 0x2    >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x1  0x716 0x2    >/dev/null 2>&1 || true
            hda-verb "${HDA_DEVICE}" 0x1  0x715 0x0    >/dev/null 2>&1 || true
        fi
    }

    apply_fix

    # Ascolta gli eventi di PipeWire/PulseAudio in inglese standard (LC_ALL=C)
    runuser -u "$ACTIVE_USER" -- env LC_ALL=C XDG_RUNTIME_DIR="/run/user/${ACTIVE_UID}" pactl subscribe 2>/dev/null | while read -r line; do
        case "$line" in
            *"'new' on sink"*|*"'change' on sink"*|*"'change' on card"*)
                apply_fix
                ;;
        esac
    done

    sleep 2
done
EOF
chmod 0755 "${BIN_PATH}"

# --- 5. Creazione e avvio del servizio systemd ---
echo "[4/4] Attivazione servizio systemd..."
cat <<EOF > "${UNIT_PATH}"
[Unit]
Description=Huawei MateBook 14s Speaker Fix (Event-Driven)
After=sound.target

[Service]
Type=simple
ExecStart=${BIN_PATH}
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now "${SERVICE_NAME}"
systemctl restart "${SERVICE_NAME}"

echo "Installazione completata! Riavvia il PC per rendere definitivo power_save=0."
