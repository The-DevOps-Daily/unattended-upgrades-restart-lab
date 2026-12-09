#!/usr/bin/env bash
# Create one throwaway Ubuntu 24.04 droplet and a firewall attached BY DROPLET ID
# (not by tag) that allows SSH from this machine's public IP only.
# Needs doctl and an SSH key registered with DigitalOcean (SSH_KEY_ID). About $0.006 an hour.
. "$(dirname "$0")/lib.sh"
SSH_KEY_ID=${SSH_KEY_ID:?set SSH_KEY_ID to your DigitalOcean SSH key id}
MYIP=$(curl -fsS -4 https://ifconfig.me)
read -r ID IP < <(doctl compute droplet create "$NAME" --image "$IMAGE" --size "$SIZE" \
  --region "$REGION" --ssh-keys "$SSH_KEY_ID" --wait --format ID,PublicIPv4 --no-header)
echo "$IP" > "$ROOT/.host"
doctl compute firewall create --name "$NAME" --droplet-ids "$ID" \
  --inbound-rules "protocol:tcp,ports:22,address:${MYIP}/32" \
  --outbound-rules "protocol:tcp,ports:all,address:0.0.0.0/0,address:::/0 protocol:udp,ports:all,address:0.0.0.0/0,address:::/0 protocol:icmp,address:0.0.0.0/0,address:::/0" \
  --format ID,Name,DropletIDs --no-header
echo "droplet $ID created; run scripts/05-prove-closed.sh before installing anything"
