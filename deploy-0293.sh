#!/usr/bin/env bash
# Vektor Facturación 0.29.3: snapshot de respaldo, descarga desde GitHub Releases,
# verificación sha256, envío por SSH, instalación en la VM (update-vm.sh) y
# prueba de humo local (dry-run de la matriz; no envía nada al PAC).
set -uo pipefail
VM=vektor-facturacion-vm
ZONE=us-east1-b
PROJECT=groovy-shore-511600-g3
ZIP_SHA=0aa647fa32de93e4246791a577b1638ee44200334928a503d711449e57df39c9
ZIP_URL="https://github.com/ventas745/vektor-deploy-0293/releases/download/v0.29.3/vektor-0.29.3.zip"
SNAP=vektor-pre-0293-$(date +%H%M)

echo "== 1. Credenciales gcloud de Cloud Shell =="
can_write() { mkdir -p "$1" 2>/dev/null && touch "$1/.vektor-write-test" 2>/dev/null && rm -f "$1/.vektor-write-test"; }
CFG="$HOME/.config/gcloud"
if ! can_write "$CFG"; then CFG="/tmp/vektor-gcloud-$USER"; mkdir -p "$CFG"; fi
export CLOUDSDK_CONFIG="$CFG"
ACT=$(gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null | head -1)
if [ -z "$ACT" ]; then echo "ERROR: sin cuenta activa (ejecuta gcloud auth login). No se desplegó nada."; exit 3; fi
gcloud config set account "$ACT" >/dev/null 2>&1
gcloud config set project "$PROJECT" >/dev/null 2>&1
echo "Cuenta activa: $ACT (proyecto $PROJECT)"
gcloud compute instances describe "$VM" --zone="$ZONE" --format="value(name)" >/dev/null 2>&1 || { echo "ERROR: sin acceso a la VM. No se desplegó nada."; exit 4; }

echo "== 2. Snapshot de respaldo $SNAP =="
DISK=$(gcloud compute instances describe "$VM" --zone="$ZONE" --format="value(disks[0].source.basename())")
gcloud compute disks snapshot "$DISK" --zone="$ZONE" --snapshot-names="$SNAP" --description="Previo_0.29.3" >/dev/null 2>&1 || { echo "ERROR: no se pudo crear el snapshot. No se desplegó nada."; exit 4; }
echo "Snapshot creado: $SNAP"

echo "== 3. Descarga del paquete =="
curl -fsSL -o /tmp/vk.zip "$ZIP_URL" || { echo "ERROR: no se pudo descargar el paquete. No se desplegó nada."; exit 5; }
echo "$ZIP_SHA  /tmp/vk.zip" | sha256sum -c || { echo "ERROR: sha256 no coincide. No se desplegó nada."; exit 5; }

echo "== 4. Envío del paquete a la VM =="
cat /tmp/vk.zip | gcloud compute ssh "$VM" --zone="$ZONE" --tunnel-through-iap --command="cat > /tmp/vk.zip" 2>&1 | grep -v -E 'WARNING|tunnel|NumPy|iap/docs|^$'
[ "${PIPESTATUS[1]}" = "0" ] || { echo "ERROR: falló el envío a la VM. No se desplegó nada."; exit 6; }
rm -f /tmp/vk.zip

echo "== 5. Instalación 0.29.3 en la VM =="
gcloud compute ssh "$VM" --zone="$ZONE" --tunnel-through-iap --command="set -e; cd /tmp; echo '$ZIP_SHA  vk.zip' | sha256sum -c; rm -rf /tmp/va /tmp/vektor-app; mkdir /tmp/va; unzip -q vk.zip -d /tmp/va; if [ -d /tmp/va/vektor ]; then mv /tmp/va/vektor /tmp/vektor-app; else mv /tmp/va /tmp/vektor-app; fi; sudo bash /tmp/vektor-app/deploy/google-cloud/update-vm.sh" 2>&1 | grep -v -E 'WARNING|tunnel|NumPy|iap/docs|^$'

echo "== 6. Prueba de humo de los generadores en la VM (dry-run, sin envío al PAC) =="
gcloud compute ssh "$VM" --zone="$ZONE" --tunnel-through-iap --command='set -e; cd /opt/vektor-facturacion; rm -rf /tmp/mx0293; install -d -o vektor /tmp/mx0293; N=$(sudo -u vektor node scripts/quadrum-matrix.mjs --dry-run --out /tmp/mx0293 | grep -c "DRY-RUN"); echo "Comprobantes generados en dry-run: $N"; sudo -u vektor node scripts/quadrum-matrix.mjs' 2>&1 | grep -v -E 'WARNING|tunnel|NumPy|iap/docs|^$'

echo "== 7. Verificación =="
sleep 3
curl -fsS https://facturacion.vektor-mx.com/api/public || echo "AVISO: /api/public no respondió."
echo
echo "FIN del script."
